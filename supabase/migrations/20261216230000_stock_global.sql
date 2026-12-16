-- Stock global par article (16/12/2026, D73). Demande : « On ne gère que la couleur et le stock du produit pas des
-- variantes. Un produit a un stock global, des couleurs et des tailles. Le client choisit une couleur et une taille. »
-- Réponses : un prix par taille (facultatif, sinon le prix de l'article) ; stocks existants remis au hasard entre 12
-- et 34 ; photos rattachables à une couleur ; maquettes SG validées.
--
-- Ce qui change :
--   * le stock (physique, réservé, seuil d'alerte) est tenu par article dans public.product_stock ; toute
--     réservation, sortie ou réintégration d'une commande s'applique au stock de l'article, quelle que soit la
--     couleur ou la taille ;
--   * les combinaisons couleur × taille restent enregistrées (product_variants) pour que panier, commandes, reçus et
--     retours sachent ce que le client a choisi ; l'équipe ne les gère plus une à une : elle déclare des couleurs,
--     des tailles et un prix par taille (set_product_options), le serveur crée ou retire les combinaisons ;
--   * le journal du stock garde l'article (product_id) et, pour les commandes, la combinaison choisie (variant_id) ;
--   * les fonctions de stock de l'équipe acceptent l'identifiant de l'article (ou, pour les anciennes versions des
--     consoles, celui d'une combinaison, ramené à son article).
-- La grille taille × couleur avec stock par case (D72) est retirée.

-- -----------------------------------------------------------------------------
-- Stock par article
-- -----------------------------------------------------------------------------
create table public.product_stock (
  product_id        uuid primary key references public.products (id) on delete cascade,
  on_hand           integer not null default 0 check (on_hand >= 0),
  reserved          integer not null default 0 check (reserved >= 0),
  reorder_threshold integer not null default 0 check (reorder_threshold >= 0),
  updated_at        timestamptz not null default now()
);
comment on table public.product_stock is
  'Stock global d''un article (D73) : physique (on_hand) et réservé. Disponible = on_hand - reserved, négatif en cas de manque (S3).';
create trigger product_stock_updated_at before update on public.product_stock
  for each row execute function private.set_updated_at();
create trigger audit_product_stock after update of reorder_threshold on public.product_stock
  for each row execute function private.audit_row();
alter table public.product_stock enable row level security;
create policy "product_stock: lecture stock.read" on public.product_stock
  for select to authenticated using ((select private.has_permission('stock.read')));

-- Journal : l'article de chaque mouvement ; la combinaison n'est renseignée que pour les commandes.
alter table public.stock_movements disable trigger stock_movements_append_only;
alter table public.stock_movements add column product_id uuid references public.products (id) on delete cascade;
update public.stock_movements m set product_id = v.product_id from public.product_variants v where v.id = m.variant_id;
alter table public.stock_movements alter column product_id set not null;
alter table public.stock_movements alter column variant_id drop not null;
alter table public.stock_movements enable trigger stock_movements_append_only;
create index stock_movements_product_idx on public.stock_movements (product_id, created_at desc);

-- Passage au stock global : réservé = réservations en cours de l'article ; physique remis au hasard entre 12 et 34
-- (décision du 16/12) ; seuil = le plus haut seuil de ses anciennes variantes. L'écart est journalisé.
with old as (
  select p.id as product_id,
         coalesce(sum(s.on_hand), 0)::integer as on_hand,
         coalesce(sum(s.reserved), 0)::integer as reserved,
         coalesce(max(s.reorder_threshold), 0)::integer as threshold
  from public.products p
  left join public.product_variants v on v.product_id = p.id
  left join public.stock_levels s on s.variant_id = v.id
  group by p.id
), fresh as (
  insert into public.product_stock (product_id, on_hand, reserved, reorder_threshold)
  select product_id, 12 + floor(random() * 23)::integer, reserved, threshold from old
  returning product_id, on_hand, reserved
)
insert into public.stock_movements (product_id, kind, quantity, on_hand_after, reserved_after, note, actor_id)
select f.product_id, 'adjustment', f.on_hand - o.on_hand, f.on_hand, f.reserved,
       'Passage au stock global : stock remis entre 12 et 34 (décision du 16/12)', null
from fresh f join old o using (product_id);

-- -----------------------------------------------------------------------------
-- Cœur transactionnel (interne)
-- -----------------------------------------------------------------------------
-- Article d'un identifiant : l'article lui-même, ou l'article d'une combinaison (anciennes consoles, commandes).
create or replace function private.product_of(p_id uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select id from public.products where id = p_id),
                  (select product_id from public.product_variants where id = p_id));
$$;
revoke all on function private.product_of(uuid) from public, anon, authenticated;

drop function if exists private.stock_lock(uuid);
drop function if exists private.stock_apply(uuid, public.stock_movement_kind, integer, integer, text, uuid);
drop function if exists public.stock_receive(uuid, integer, text);
drop function if exists public.stock_count(uuid, integer, text);
drop function if exists public.stock_set_threshold(uuid, integer);
drop function if exists public.stock_overview(text, boolean);
drop function if exists public.stock_history(uuid, integer);

-- Verrouille la ligne de stock d'un article (la crée à zéro si besoin).
create or replace function private.stock_lock(p_product_id uuid)
returns public.product_stock
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.product_stock;
begin
  if not exists (select 1 from public.products where id = p_product_id) then
    raise exception 'Article introuvable.' using errcode = 'P0002';
  end if;
  insert into public.product_stock (product_id) values (p_product_id) on conflict (product_id) do nothing;
  select * into v_row from public.product_stock where product_id = p_product_id for update;
  return v_row;
end;
$$;

-- Applique un mouvement au stock de l'article et le journalise. p_id : article ou combinaison (gardée au journal).
create or replace function private.stock_apply(
  p_id uuid,
  p_kind public.stock_movement_kind,
  p_on_hand_delta integer,
  p_reserved_delta integer,
  p_note text,
  p_order_id uuid
)
returns public.product_stock
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_product uuid := private.product_of(p_id);
  v_variant uuid := (select id from public.product_variants where id = p_id);
  v_row public.product_stock;
begin
  if v_product is null then
    raise exception 'Article introuvable.' using errcode = 'P0002';
  end if;
  v_row := private.stock_lock(v_product);
  if v_row.on_hand + p_on_hand_delta < 0 then
    raise exception 'Stock insuffisant : % article(s) en stock.', v_row.on_hand using errcode = '22023';
  end if;
  if v_row.reserved + p_reserved_delta < 0 then
    raise exception 'Impossible de libérer plus que la quantité réservée (%).', v_row.reserved using errcode = '22023';
  end if;
  update public.product_stock
     set on_hand = on_hand + p_on_hand_delta, reserved = reserved + p_reserved_delta
   where product_id = v_product
  returning * into v_row;
  insert into public.stock_movements (product_id, variant_id, kind, quantity, on_hand_after, reserved_after, note, order_id)
  values (
    v_product, v_variant, p_kind,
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
  v_row public.product_stock;
begin
  if p_quantity is null or p_quantity <= 0 then
    raise exception 'Quantité à réserver invalide.' using errcode = '22023';
  end if;
  v_row := private.stock_apply(p_variant_id, 'reservation', 0, p_quantity, null, p_order_id);
  return greatest(0, v_row.reserved - v_row.on_hand);
end;
$$;

revoke all on function private.stock_lock(uuid) from public, anon, authenticated;
revoke all on function private.stock_apply(uuid, public.stock_movement_kind, integer, integer, text, uuid) from public, anon, authenticated;
revoke all on function private.stock_reserve(uuid, integer, uuid) from public, anon, authenticated;

-- -----------------------------------------------------------------------------
-- Fonctions de l'équipe (stock.manage / stock.read) : p_product_id = article (ou combinaison, ramenée à l'article)
-- -----------------------------------------------------------------------------
create or replace function public.stock_receive(p_product_id uuid, p_quantity integer, p_note text default null)
returns public.product_stock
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
  return private.stock_apply(private.product_of(p_product_id), 'receipt', p_quantity, 0, p_note, null);
end;
$$;

-- Inventaire : le stock compté remplace le stock théorique ; l'écart est journalisé.
create or replace function public.stock_count(p_product_id uuid, p_counted integer, p_note text default null)
returns public.product_stock
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_product uuid := private.product_of(p_product_id);
  v_row public.product_stock;
begin
  if not private.has_permission('stock.manage') then
    raise exception 'Permission stock.manage requise.' using errcode = '42501';
  end if;
  if p_counted is null or p_counted < 0 or p_counted > 1000000 then
    raise exception 'Indiquez la quantité comptée (0 ou plus).' using errcode = '22023';
  end if;
  if v_product is null then
    raise exception 'Article introuvable.' using errcode = 'P0002';
  end if;
  v_row := private.stock_lock(v_product);
  return private.stock_apply(v_product, 'adjustment', p_counted - v_row.on_hand, 0, p_note, null);
end;
$$;

create or replace function public.stock_set_threshold(p_product_id uuid, p_threshold integer)
returns public.product_stock
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_product uuid := private.product_of(p_product_id);
  v_row public.product_stock;
begin
  if not private.has_permission('stock.manage') then
    raise exception 'Permission stock.manage requise.' using errcode = '42501';
  end if;
  if p_threshold is null or p_threshold < 0 or p_threshold > 100000 then
    raise exception 'Indiquez un seuil d''alerte de 0 ou plus.' using errcode = '22023';
  end if;
  if v_product is null then
    raise exception 'Article introuvable.' using errcode = 'P0002';
  end if;
  perform private.stock_lock(v_product);
  update public.product_stock set reorder_threshold = p_threshold where product_id = v_product returning * into v_row;
  return v_row;
end;
$$;

-- Page Stock : une ligne par article (archivés exclus), état d'alerte (S5).
create or replace function public.stock_overview(p_search text default null, p_alert_only boolean default false)
returns table (
  product_id uuid,
  product_name text,
  status text,
  thumb_path text,
  colors integer,
  sizes integer,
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
    select p.id, p.name, p.status::text as status, private.product_thumb(p.id) as thumb,
           (select count(distinct lower(v.color_name)) from public.product_variants v
            where v.product_id = p.id and v.archived_at is null and v.color_name is not null)::integer as colors,
           (select count(distinct upper(v.size)) from public.product_variants v
            where v.product_id = p.id and v.archived_at is null and v.size is not null)::integer as sizes,
           coalesce(s.on_hand, 0) as on_hand,
           coalesce(s.reserved, 0) as reserved,
           coalesce(s.on_hand, 0) - coalesce(s.reserved, 0) as available,
           coalesce(s.reorder_threshold, 0) as reorder_threshold
    from public.products p
    left join public.product_stock s on s.product_id = p.id
    where p.status <> 'archived'
      and (p_search is null or btrim(p_search) = '' or p.name ilike '%' || btrim(p_search) || '%')
  )
  select r.id, r.name, r.status, r.thumb, r.colors, r.sizes, r.on_hand, r.reserved, r.available, r.reorder_threshold,
         case
           when r.available < 0 then 'shortage'
           when r.available = 0 then 'out'
           when r.available <= r.reorder_threshold then 'reorder'
           else 'ok'
         end
  from rows r
  where not p_alert_only or r.available <= r.reorder_threshold
  order by
    case when r.available < 0 then 0 when r.available = 0 then 1 when r.available <= r.reorder_threshold then 2 else 3 end,
    r.name;
end;
$$;

-- Stock disponible par article (colonne « Stock » de la liste du catalogue).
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
  select s.product_id, (s.on_hand - s.reserved)::integer,
         (case when s.on_hand - s.reserved <= s.reorder_threshold then 1 else 0 end)::integer
  from public.product_stock s;
end;
$$;

-- Historique d'un article (le plus récent d'abord) ; la combinaison est indiquée pour les commandes.
create or replace function public.stock_history(p_product_id uuid, p_limit integer default 50)
returns table (
  id uuid, kind public.stock_movement_kind, quantity integer, on_hand_after integer, reserved_after integer,
  note text, order_id uuid, order_number text, variant_label text, actor_name text, created_at timestamptz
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
  select m.id, m.kind, m.quantity, m.on_hand_after, m.reserved_after, m.note, m.order_id, o.number,
         nullif(concat_ws(' · ', v.color_name, v.size), ''),
         nullif(btrim(concat_ws(' ', pr.last_name, pr.first_name)), '') as actor_name,
         m.created_at
  from public.stock_movements m
  left join public.orders o on o.id = m.order_id
  left join public.product_variants v on v.id = m.variant_id
  left join public.profiles pr on pr.id = m.actor_id
  where m.product_id = private.product_of(p_product_id)
  order by m.created_at desc, m.id
  limit least(greatest(coalesce(p_limit, 50), 1), 200);
end;
$$;

-- Réglages en série : [{ product_id (ou variant_id), mode : add | set, quantity }].
create or replace function public.stock_apply_many(p_items jsonb, p_note text default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_item jsonb;
  v_count integer := 0;
  v_mode text;
  v_qty integer;
  v_product uuid;
begin
  if not private.has_permission('stock.manage') then
    raise exception 'Permission stock.manage requise.' using errcode = '42501';
  end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Aucun article à régler.' using errcode = '22023';
  end if;
  if jsonb_array_length(p_items) > 200 then
    raise exception 'Trop d''articles en une fois (200 au plus).' using errcode = '22023';
  end if;
  for v_item in select * from jsonb_array_elements(p_items) loop
    v_product := private.product_of(coalesce(v_item ->> 'product_id', v_item ->> 'variant_id')::uuid);
    v_mode := v_item ->> 'mode';
    v_qty := (v_item ->> 'quantity')::integer;
    if v_product is null then
      raise exception 'Article introuvable.' using errcode = 'P0002';
    end if;
    if v_mode = 'add' then
      if v_qty <> 0 then
        perform public.stock_receive(v_product, v_qty, coalesce(p_note, 'Réception'));
        v_count := v_count + 1;
      end if;
    elsif v_mode = 'set' then
      if v_qty is distinct from (select on_hand from public.product_stock where product_id = v_product) then
        perform public.stock_count(v_product, v_qty, coalesce(p_note, 'Inventaire'));
        v_count := v_count + 1;
      end if;
    else
      raise exception 'Mode inconnu : %.', v_mode using errcode = '22023';
    end if;
  end loop;
  return v_count;
end;
$$;

revoke all on function public.stock_receive(uuid, integer, text) from public, anon;
revoke all on function public.stock_count(uuid, integer, text) from public, anon;
revoke all on function public.stock_set_threshold(uuid, integer) from public, anon;
revoke all on function public.stock_overview(text, boolean) from public, anon;
revoke all on function public.stock_history(uuid, integer) from public, anon;
grant execute on function public.stock_receive(uuid, integer, text) to authenticated;
grant execute on function public.stock_count(uuid, integer, text) to authenticated;
grant execute on function public.stock_set_threshold(uuid, integer) to authenticated;
grant execute on function public.stock_overview(text, boolean) to authenticated;
grant execute on function public.stock_history(uuid, integer) to authenticated;

-- « Plus que N » côté client : le reste de l'article, donné pour chaque combinaison proposée (même forme qu'avant).
create or replace function public.product_low_stock(p_product_id uuid)
returns table (variant_id uuid, remaining integer)
language sql
stable
security definer
set search_path = ''
as $$
  select v.id, (s.on_hand - s.reserved)::integer
  from public.product_variants v
  join public.product_stock s on s.product_id = v.product_id
  where v.product_id = p_product_id and v.archived_at is null and v.availability = 'available'
    and private.product_is_public(p_product_id)
    and s.on_hand - s.reserved between 1 and 5;
$$;

-- Retour en stock : quand l'article redevient disponible, toutes les alertes « stock » de l'article partent.
create or replace function private.notify_back_in_stock(p_product uuid, p_variant uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  a record;
  v_name text := (select name from public.products where id = p_product);
begin
  for a in delete from public.product_alerts
           where product_id = p_product and kind = 'stock'
             and (p_variant is null or variant_id is null or variant_id = p_variant)
           returning user_id loop
    perform private.notify(a.user_id, 'alert.back_in_stock', jsonb_build_object('article', v_name),
                           jsonb_build_object('route', '/boutique/produit/' || p_product));
  end loop;
end;
$$;

create or replace function private.on_stock_back()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.on_hand - new.reserved > 0 and old.on_hand - old.reserved <= 0 then
    perform private.notify_back_in_stock(new.product_id, null);
  end if;
  return null;
end;
$$;
create trigger product_stock_back_in_stock after update on public.product_stock
  for each row execute function private.on_stock_back();

-- La grille taille × couleur avec stock par case (D72) est remplacée par les couleurs et tailles de l'article.
drop function if exists public.create_product_with_variants(jsonb, jsonb);
drop function if exists public.add_variants(uuid, jsonb);
drop function if exists private.add_variants_with_stock(uuid, jsonb);

-- -----------------------------------------------------------------------------
-- Couleurs, tailles et prix par taille d'un article
-- -----------------------------------------------------------------------------
-- Lecture : couleurs (nom, teinte, nombre de photos), tailles, prix par taille, stock.
create or replace function private.product_options_json(p_product_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with v as (
    select * from public.product_variants where product_id = p_product_id and archived_at is null
  ), colors as (
    select min(color_name) as name, (array_agg(color_hex order by position) filter (where color_hex is not null))[1] as hex,
           min(position) as pos, lower(color_name) as k
    from v where color_name is not null group by lower(color_name)
  ), sizes as (
    select upper(size) as name, min(position) as pos,
           (array_agg(price_fcfa order by position) filter (where price_fcfa is not null))[1] as price
    from v where size is not null group by upper(size)
  )
  select jsonb_build_object(
    'colors', coalesce((select jsonb_agg(jsonb_build_object('name', c.name, 'hex', c.hex,
              'photos', (select count(*) from public.product_media m join public.product_variants mv on mv.id = m.variant_id
                         where m.product_id = p_product_id and lower(mv.color_name) = c.k))
              order by c.pos) from colors c), '[]'),
    'sizes', coalesce((select jsonb_agg(s.name order by s.pos) from sizes s), '[]'),
    'size_prices', coalesce((select jsonb_object_agg(s.name, s.price) from sizes s where s.price is not null), '{}'),
    'stock', (select jsonb_build_object('on_hand', coalesce(st.on_hand, 0), 'reserved', coalesce(st.reserved, 0),
                                         'available', coalesce(st.on_hand, 0) - coalesce(st.reserved, 0),
                                         'reorder_threshold', coalesce(st.reorder_threshold, 0))
              from (select 1) x left join public.product_stock st on st.product_id = p_product_id)
  )
$$;
revoke all on function private.product_options_json(uuid) from public, anon, authenticated;

create or replace function public.product_options(p_product_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not (private.has_permission('catalog.manage') or private.has_permission('stock.read')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.products where id = p_product_id) then
    raise exception 'Article introuvable.' using errcode = 'P0002';
  end if;
  return private.product_options_json(p_product_id);
end;
$$;
revoke all on function public.product_options(uuid) from public, anon;
grant execute on function public.product_options(uuid) to authenticated;

-- Enregistre couleurs, tailles et prix par taille. Le serveur tient une combinaison par couleur × taille (sans taille :
-- une par couleur ; sans couleur : une par taille ; ni l'un ni l'autre : une seule) ; les combinaisons retirées sont
-- archivées (jamais effacées : commandes et retours y renvoient). p_colors : [{ name, hex, from }] où « from » est
-- l'ancien nom d'une couleur renommée (ses photos la suivent). p_size_prices : { "XXL": 5500 } (vide = prix de l'article).
create or replace function public.set_product_options(
  p_product_id uuid,
  p_colors jsonb,
  p_sizes jsonb,
  p_size_prices jsonb default '{}'
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_slug text;
  v_colors jsonb := coalesce(p_colors, '[]');
  v_sizes text[];
  v_c jsonb;
  v_name text;
  v_hex text;
  v_from text;
  v_size text;
  v_price integer;
  v_id uuid;
  v_keep uuid[] := '{}';
  v_pos integer := 0;
  v_ci integer := 0;
  v_cs jsonb;
  v_ss text[];
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select slug into v_slug from public.products where id = p_product_id for update;
  if v_slug is null then
    raise exception 'Article introuvable.' using errcode = 'P0002';
  end if;
  if jsonb_typeof(v_colors) <> 'array' or jsonb_typeof(coalesce(p_sizes, '[]')) <> 'array'
     or jsonb_typeof(coalesce(p_size_prices, '{}')) <> 'object' then
    raise exception 'Couleurs, tailles ou prix mal formés.' using errcode = '22023';
  end if;
  if jsonb_array_length(v_colors) > 20 or jsonb_array_length(coalesce(p_sizes, '[]')) > 30 then
    raise exception 'Pas plus de 20 couleurs et 30 tailles.' using errcode = '22023';
  end if;

  -- Tailles : majuscules, sans doublon, dans l'ordre donné.
  select coalesce(array_agg(s order by o), '{}') into v_sizes
  from (select distinct on (upper(btrim(x))) upper(btrim(x)) as s, o
        from jsonb_array_elements_text(coalesce(p_sizes, '[]')) with ordinality t(x, o)
        where btrim(x) <> '' order by upper(btrim(x)), o) d;
  if exists (select 1 from unnest(v_sizes) s where char_length(s) > 20) then
    raise exception 'Une taille fait 20 caractères au plus.' using errcode = '22023';
  end if;

  -- Couleurs : nom obligatoire (40 caractères), sans doublon, teinte #RRGGBB facultative.
  for v_c in select * from jsonb_array_elements(v_colors) loop
    v_name := btrim(coalesce(v_c ->> 'name', ''));
    v_hex := nullif(upper(btrim(coalesce(v_c ->> 'hex', ''))), '');
    if v_name = '' or char_length(v_name) > 40 then
      raise exception 'Chaque couleur a un nom (40 caractères au plus).' using errcode = '22023';
    end if;
    if v_hex is not null and v_hex !~ '^#[0-9A-F]{6}$' then
      raise exception 'Couleur « % » : code au format #RRGGBB.', v_name using errcode = '22023';
    end if;
  end loop;
  if (select count(*) from jsonb_array_elements(v_colors) e) <>
     (select count(distinct lower(btrim(e ->> 'name'))) from jsonb_array_elements(v_colors) e) then
    raise exception 'Deux couleurs portent le même nom.' using errcode = '22023';
  end if;

  -- Couleurs renommées : les combinaisons (et leurs photos) gardent leur place.
  for v_c in select * from jsonb_array_elements(v_colors) loop
    v_name := btrim(v_c ->> 'name');
    v_from := nullif(btrim(coalesce(v_c ->> 'from', '')), '');
    if v_from is not null and lower(v_from) <> lower(v_name) then
      update public.product_variants set color_name = v_name
       where product_id = p_product_id and archived_at is null and lower(color_name) = lower(v_from);
    end if;
  end loop;

  -- Une combinaison par couleur × taille : reprise (même archivée) ou créée.
  v_cs := case when jsonb_array_length(v_colors) = 0 then '[null]'::jsonb else v_colors end;
  v_ss := case when cardinality(v_sizes) = 0 then array[null::text] else v_sizes end;
  for v_c in select * from jsonb_array_elements(v_cs) loop
    v_ci := v_ci + 1;
    v_name := nullif(btrim(coalesce(v_c ->> 'name', '')), '');
    v_hex := nullif(upper(btrim(coalesce(v_c ->> 'hex', ''))), '');
    foreach v_size in array v_ss loop
      v_pos := v_pos + 1;
      v_price := case when v_size is null then null else nullif(p_size_prices ->> v_size, '')::integer end;
      if v_price is not null and (v_price < 0 or v_price > 10000000) then
        raise exception 'Prix de la taille % invalide.', v_size using errcode = '22023';
      end if;
      select id into v_id from public.product_variants
       where product_id = p_product_id
         and upper(coalesce(size, '')) = coalesce(v_size, '')
         and lower(coalesce(color_name, '')) = lower(coalesce(v_name, ''))
       order by archived_at nulls first, created_at
       limit 1;
      if v_id is null then
        insert into public.product_variants (product_id, sku, size, color_name, color_hex, position, price_fcfa)
        values (p_product_id, private.variant_sku(v_slug, v_size, v_name), v_size, v_name, v_hex, v_ci * 100 + v_pos, v_price)
        returning id into v_id;
      else
        update public.product_variants
           set archived_at = null, availability = 'available', size = v_size, color_name = v_name, color_hex = v_hex,
               position = v_ci * 100 + v_pos, price_fcfa = v_price
         where id = v_id;
      end if;
      v_keep := v_keep || v_id;
    end loop;
  end loop;

  update public.product_variants set archived_at = now()
   where product_id = p_product_id and archived_at is null and not (id = any (v_keep));

  -- Photos rattachées à une combinaison retirée : vers une combinaison active de la même couleur, sinon communes.
  update public.product_media m
     set variant_id = (select a.id from public.product_variants a
                       join public.product_variants old on old.id = m.variant_id
                       where a.product_id = p_product_id and a.archived_at is null
                         and lower(coalesce(a.color_name, '')) = lower(coalesce(old.color_name, ''))
                       order by a.position limit 1)
   where m.product_id = p_product_id and m.variant_id is not null
     and exists (select 1 from public.product_variants x where x.id = m.variant_id and x.archived_at is not null);

  perform private.stock_lock(p_product_id);
  return private.product_options_json(p_product_id);
end;
$$;
revoke all on function public.set_product_options(uuid, jsonb, jsonb, jsonb) from public, anon;
grant execute on function public.set_product_options(uuid, jsonb, jsonb, jsonb) to authenticated;

-- Photo rattachée à une couleur (null = toutes couleurs).
create or replace function public.set_media_color(p_media_id uuid, p_color text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_product uuid;
  v_variant uuid;
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select product_id into v_product from public.product_media where id = p_media_id;
  if v_product is null then
    raise exception 'Photo introuvable.' using errcode = 'P0002';
  end if;
  if nullif(btrim(coalesce(p_color, '')), '') is not null then
    select id into v_variant from public.product_variants
     where product_id = v_product and archived_at is null and lower(color_name) = lower(btrim(p_color))
     order by position limit 1;
    if v_variant is null then
      raise exception 'Couleur « % » absente de l''article.', p_color using errcode = '22023';
    end if;
  end if;
  update public.product_media set variant_id = v_variant where id = p_media_id;
end;
$$;
revoke all on function public.set_media_color(uuid, text) from public, anon;
grant execute on function public.set_media_color(uuid, text) to authenticated;

-- Nouvel article (brouillon) avec ses couleurs, tailles, prix par taille et stock de départ, en une transaction.
create or replace function public.create_product_full(
  p_product jsonb,
  p_colors jsonb default '[]',
  p_sizes jsonb default '[]',
  p_size_prices jsonb default '{}',
  p_stock integer default 0,
  p_threshold integer default 0
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if coalesce(p_stock, 0) < 0 or coalesce(p_stock, 0) > 100000 then
    raise exception 'Stock de départ entre 0 et 100 000.' using errcode = '22023';
  end if;
  if (coalesce(p_stock, 0) > 0 or coalesce(p_threshold, 0) > 0) and not private.has_permission('stock.manage') then
    raise exception 'La saisie du stock demande la permission « Stock ».' using errcode = '42501';
  end if;
  insert into public.products (category_id, slug, name, description, product_kind, position, price_fcfa,
                               promo_price_fcfa, promo_starts_at, promo_ends_at, status)
  values (nullif(p_product ->> 'category_id', '')::uuid,
          p_product ->> 'slug',
          btrim(p_product ->> 'name'),
          nullif(btrim(coalesce(p_product ->> 'description', '')), ''),
          nullif(btrim(coalesce(p_product ->> 'product_kind', '')), ''),
          coalesce((p_product ->> 'position')::integer, 0),
          (p_product ->> 'price_fcfa')::integer,
          (p_product ->> 'promo_price_fcfa')::integer,
          (p_product ->> 'promo_starts_at')::timestamptz,
          (p_product ->> 'promo_ends_at')::timestamptz,
          'draft')
  returning id into v_id;
  perform public.set_product_options(v_id, p_colors, p_sizes, p_size_prices);
  if coalesce(p_stock, 0) > 0 then
    perform private.stock_apply(v_id, 'receipt', p_stock, 0, 'Stock de départ', null);
  end if;
  if coalesce(p_threshold, 0) > 0 then
    update public.product_stock set reorder_threshold = p_threshold where product_id = v_id;
  end if;
  return private.product_options_json(v_id) || jsonb_build_object('id', v_id);
end;
$$;
revoke all on function public.create_product_full(jsonb, jsonb, jsonb, jsonb, integer, integer) from public, anon;
grant execute on function public.create_product_full(jsonb, jsonb, jsonb, jsonb, integer, integer) to authenticated;

-- Tout nouvel article a sa ligne de stock.
create or replace function private.product_stock_row()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.product_stock (product_id) values (new.id) on conflict (product_id) do nothing;
  return null;
end;
$$;
create trigger products_stock_row after insert on public.products
  for each row execute function private.product_stock_row();

-- -----------------------------------------------------------------------------
-- Fonctions existantes ramenées au stock de l'article (corps repris tels quels, seule la lecture du stock change)
-- -----------------------------------------------------------------------------
create or replace function public.admin_dashboard(p_from date default null, p_to date default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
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
    select o.id, o.status, o.total_fcfa, o.owner_id, private.local_day(o.created_at) as day
    from public.orders o
    where private.local_day(o.created_at) between v_from and v_to
  ), period_payments as (
    select p.amount_fcfa, private.local_day(p.received_at) as day
    from public.payments p
    where p.voided_at is null and private.local_day(p.received_at) between v_from and v_to
  ), open_orders as (
    select o.status, greatest(o.total_fcfa - private.order_paid(o.id), 0) as balance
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
    select p.name as product_name, null::text as sku, null::text as size, null::text as color_name,
           coalesce(s.on_hand, 0) - coalesce(s.reserved, 0) as available,
           coalesce(s.reorder_threshold, 0) as threshold
    from public.products p
    left join public.product_stock s on s.product_id = p.id
    where p.status <> 'archived'
      and coalesce(s.on_hand, 0) - coalesce(s.reserved, 0) <= coalesce(s.reorder_threshold, 0)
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
                                  where status in ('delivered', 'collected'))) end,
    'days', (select coalesce(jsonb_agg(jsonb_build_object(
               'day', d.day,
               'orders', (select count(*) from period_orders po where po.day = d.day))
               || case when v_finance then jsonb_build_object(
                    'ordered_fcfa', (select coalesce(sum(total_fcfa), 0) from period_orders po
                                     where po.day = d.day and po.status <> 'cancelled'),
                    'cashed_fcfa', (select coalesce(sum(amount_fcfa), 0) from period_payments pp where pp.day = d.day))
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
$$;

create or replace function public.admin_stats(p_from date default null, p_to date default null, p_group text default 'day')
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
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
      (select coalesce(sum(ok.total_fcfa), 0) from ok where (case p_group when 'day' then private.local_day(ok.created_at)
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
    select o.id, o.number, o.owner_id, o.status, o.total_fcfa - coalesce((select sum(p.amount_fcfa) from public.payments p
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
      'basket_new_fcfa', case when v_finance then (select round(avg(ok.total_fcfa)) from ok join firsts f on f.owner_id = ok.owner_id
                                                   where private.local_day(f.first_at) between v_from and v_to) end,
      'basket_returning_fcfa', case when v_finance then (select round(avg(ok.total_fcfa)) from ok join firsts f on f.owner_id = ok.owner_id
                                                         where private.local_day(f.first_at) < v_from) end),
    'top_customers', case when v_people then (select coalesce(jsonb_agg(jsonb_build_object('id', owner_id, 'name', private.person_name(owner_id),
                       'orders', n, 'amount_fcfa', case when v_finance then a end) order by a desc), '[]')
                     from (select owner_id, count(*) as n, sum(total_fcfa) as a from ok where owner_id is not null
                           group by owner_id order by 3 desc limit 5) x) end,
    'to_relaunch', case when v_people then (select coalesce(jsonb_agg(jsonb_build_object('id', l.owner_id, 'name', private.person_name(l.owner_id),
                       'orders', l.n, 'days', v_today - private.local_day(l.last_at),
                       'whatsapp', coalesce(pf.whatsapp_e164,
                         (select o.contact_phone from public.orders o where o.owner_id = l.owner_id order by o.created_at desc limit 1)))
                       order by l.last_at desc), '[]')
                     from (select * from last_orders where private.local_day(last_at) < v_today - 60 order by last_at desc limit 10) l
                     left join public.profiles pf on pf.id = l.owner_id) end,
    'dues', case when v_people and v_finance then (select coalesce(jsonb_agg(jsonb_build_object('order_id', id, 'number', number,
                  'name', private.person_name(owner_id), 'status', status, 'balance_fcfa', balance) order by balance desc), '[]')
                from (select * from open_orders where balance > 0 order by balance desc limit 10) x) end
  ) into v_result;
  return v_result;
end;
$$;

create or replace function public.console_overview()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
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
      'to_confirm', (select count(*) from public.orders where status = 'received'),
      'to_prepare', (select count(*) from public.orders where status in ('approved', 'production_preparation')),
      'ready', (select count(*) from public.orders where status in ('ready', 'ready_for_pickup')),
      'out_for_delivery', (select count(*) from public.orders where status = 'out_for_delivery'),
      'unassigned', (select count(*) from public.orders where fulfillment = 'delivery' and courier_id is null
                     and status in ('approved', 'production_preparation', 'ready')),
      'recent', (select coalesce(jsonb_agg(r order by r.created_at desc), '[]') from (
                   select o.id, o.number, o.status, o.total_fcfa, o.created_at,
                          coalesce(private.person_name(o.owner_id), 'Compte supprimé') as customer
                   from public.orders o order by o.created_at desc limit 5) r));
  end if;
  if v_finance then
    v := v || jsonb_build_object(
      'cashed_today', (select coalesce(sum(amount_fcfa), 0) from public.payments
                       where voided_at is null and (received_at at time zone 'Africa/Ouagadougou')::date = v_today),
      'sales_today', (select coalesce(sum(total_fcfa), 0) from public.orders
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
    v := v || jsonb_build_object('low_stock', (select count(*) from public.product_stock s
      join public.products p on p.id = s.product_id and p.status <> 'archived'
      where s.on_hand - s.reserved <= 3));
  end if;
  return v;
end;
$$;

create or replace function private.order_stock_on_status()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record;
  v_short integer;
  v_missing text := '';
  v_user uuid;
  v_on_hand integer;
  v_out integer;
begin
  if new.status = old.status then
    return null;
  end if;
  if new.status = 'approved' then
    -- S2 : réservation à la confirmation ; S3 : jamais de refus, l'équipe stock est alertée du manque.
    for r in
      select l.variant_id, sum(l.quantity)::integer as q,
             concat_ws(' · ', min(i.product_name), min(l.color_name), min(l.size)) as label
      from public.order_item_lines l
      join public.order_items i on i.id = l.order_item_id
      where i.order_id = new.id
      group by l.variant_id
      order by min(i.position)
    loop
      v_short := private.stock_reserve(r.variant_id, r.q, new.id);
      if v_short > 0 then
        v_missing := v_missing || case when v_missing = '' then '' else ', ' end
                     || r.label || ' (manque ' || v_short || ')';
      end if;
    end loop;
    if v_missing <> '' then
      for v_user in select private.users_with_permission('stock.manage') loop
        perform private.notify(v_user, 'team.stock.shortage',
          jsonb_build_object('numero', new.number, 'manque', v_missing),
          jsonb_build_object('route', '/admin/commandes/' || new.id, 'order_id', new.id));
      end loop;
    end if;
  elsif new.status = 'production_preparation' then
    -- Préparation permise même sans stock (décision 1) : on sort ce qui est en stock, on libère le reste.
    for r in
      select o.variant_id, o.quantity as q,
             concat_ws(' · ', p.name, v.color_name, v.size) as label
      from private.order_reserved(new.id) o
      join public.product_variants v on v.id = o.variant_id
      join public.products p on p.id = v.product_id
    loop
      select coalesce(s.on_hand, 0) into v_on_hand from public.product_stock s
       where s.product_id = (select product_id from public.product_variants where id = r.variant_id);
      v_out := least(coalesce(v_on_hand, 0), r.q);
      if v_out > 0 then
        perform private.stock_consume(r.variant_id, v_out, new.id);
      end if;
      if r.q > v_out then
        perform private.stock_release(r.variant_id, r.q - v_out, new.id);
        v_missing := v_missing || case when v_missing = '' then '' else ', ' end
                     || r.label || ' (manque ' || (r.q - v_out) || ')';
      end if;
    end loop;
    if v_missing <> '' then
      for v_user in select private.users_with_permission('stock.manage') loop
        perform private.notify(v_user, 'team.stock.prepared_short',
          jsonb_build_object('numero', new.number, 'manque', v_missing),
          jsonb_build_object('route', '/admin/commandes/' || new.id, 'order_id', new.id));
      end loop;
    end if;
  elsif new.status = 'cancelled' then
    for r in select * from private.order_reserved(new.id) loop
      perform private.stock_release(r.variant_id, r.quantity, new.id);
    end loop;
    -- Réintégration automatique des articles déjà sortis (décision 2).
    for r in select * from private.order_consumed(new.id) loop
      perform private.stock_apply(r.variant_id, 'receipt', r.quantity, 0,
        'Réintégration : commande ' || new.number || ' annulée', new.id);
    end loop;
  end if;
  return null;
end;
$$;

create or replace function public.seed_test_tshirts()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  c record;
  p record;
  v_cat uuid;
  v_pid uuid;
  v_vid uuid;
  v_first_of_color uuid;
  v_sizes text[];
  v_size text;
  v_color text;
  v_hex text;
  v_code text;
  v_pos integer;
  v_media integer;
  v_img integer;
  v_on_hand integer;
  v_created integer := 0;
  v_uploads jsonb := '[]';
  v_path text;
  v_desc text;
  v_colors jsonb := '{"Noir":"#111827","Blanc":"#FFFFFF","Orange":"#FF7A00","Vert":"#10B981","Sable":"#E9DCC7",
    "Bleu nuit":"#1E3A8A","Rouge":"#DC2626","Gris chiné":"#9CA3AF","Rose":"#F9A8D4","Jaune":"#FACC15"}';
  v_codes jsonb := '{"Noir":"NOIR","Blanc":"BLANC","Orange":"ORANGE","Vert":"VERT","Sable":"SABLE",
    "Bleu nuit":"BLEU","Rouge":"ROUGE","Gris chiné":"GRIS","Rose":"ROSE","Jaune":"JAUNE"}';
begin
  -- Catégories de test (créées si absentes).
  for c in select * from (values
      ('test-t-shirts-homme', 'T-shirts Homme', 1),
      ('test-t-shirts-femme', 'T-shirts Femme', 2),
      ('test-t-shirts-enfant', 'T-shirts Enfant', 3),
      ('test-t-shirts-oversize', 'T-shirts Oversize', 4)) as t(slug, name, pos)
  loop
    insert into public.categories (slug, name, description, position, status, is_test)
    values (c.slug, c.name, 'Catégorie de démonstration (données de test).', 100 + c.pos, 'published', true)
    on conflict (slug) do nothing;
  end loop;

  for p in select * from (values
      -- n, catégorie, nom, prix, promo, fin de promo (jours), couleurs, gamme
      (1, 'homme', 'T-shirt Burkina Fière', 5000, 4000, 3, array['Noir', 'Blanc', 'Vert'], 'adulte'),
      (2, 'homme', 'T-shirt Ouaga Vibes', 6000, null, null, array['Blanc', 'Noir'], 'adulte'),
      (3, 'homme', 'T-shirt Faso Dan Fani', 6500, 5500, null, array['Sable', 'Noir', 'Orange'], 'adulte'),
      (4, 'homme', 'T-shirt Sahel Sunset', 5000, null, null, array['Orange', 'Sable'], 'adulte'),
      (5, 'homme', 'T-shirt Wend Kuuni', 5500, null, null, array['Bleu nuit', 'Blanc'], 'adulte'),
      (6, 'homme', 'T-shirt Kadiogo Street', 6000, 5000, 5, array['Gris chiné', 'Noir'], 'adulte'),
      (7, 'femme', 'T-shirt Yennenga', 6000, 4800, 2, array['Rouge', 'Noir', 'Blanc'], 'adulte'),
      (8, 'femme', 'T-shirt Bobo Groove', 5500, null, null, array['Jaune', 'Blanc'], 'adulte'),
      (9, 'femme', 'T-shirt Kongoussi Bloom', 5500, null, null, array['Rose', 'Blanc', 'Vert'], 'adulte'),
      (10, 'femme', 'T-shirt Faso Queen', 6000, null, null, array['Noir', 'Orange'], 'adulte'),
      (11, 'femme', 'T-shirt Karité Doux', 5500, 4500, null, array['Sable', 'Rose'], 'adulte'),
      (12, 'femme', 'T-shirt Mood Pastel', 5000, null, null, array['Rose', 'Jaune', 'Blanc'], 'adulte'),
      (13, 'enfant', 'T-shirt Petit Étalon', 3500, 3000, 4, array['Vert', 'Rouge'], 'enfant'),
      (14, 'enfant', 'T-shirt Mini Mood', 3500, null, null, array['Orange', 'Blanc'], 'enfant'),
      (15, 'enfant', 'T-shirt Lion du Faso', 4000, null, null, array['Jaune', 'Vert', 'Bleu nuit'], 'enfant'),
      (16, 'enfant', 'T-shirt Récré', 3000, null, null, array['Bleu nuit', 'Rouge'], 'enfant'),
      (17, 'oversize', 'T-shirt Oversize Harmattan', 8000, 6500, 1, array['Sable', 'Noir'], 'oversize'),
      (18, 'oversize', 'T-shirt Oversize Laafi', 7500, null, null, array['Blanc', 'Vert'], 'oversize'),
      (19, 'oversize', 'T-shirt Oversize Nuit de Ouaga', 9000, null, null, array['Noir', 'Bleu nuit'], 'oversize'),
      (20, 'oversize', 'T-shirt Oversize Barka', 8500, 7500, null, array['Gris chiné', 'Orange', 'Noir'], 'oversize'))
    as t(n, cat, name, price, promo, promo_days, colors, gamme)
  loop
    continue when exists (select 1 from public.products where slug = 'test-t-shirt-' || p.n);
    select id into v_cat from public.categories where slug = 'test-t-shirts-' || p.cat;
    v_desc := case p.gamme
      when 'enfant' then 'Coton peigné 160 g/m², doux pour la peau des enfants. Coupe droite confortable, col rond côtelé, coutures renforcées pour la récré.'
      when 'oversize' then 'Coton épais 220 g/m², tombé ample et structuré. Coupe oversize, épaules tombantes, col rond large. Taille grand : prenez votre taille habituelle pour un effet ample.'
      else 'Coton peigné 180 g/m², doux et respirant. Coupe droite, col rond côtelé, coutures renforcées. Impression résistante au lavage.'
    end || E'\n\nEntretien : lavage à 30 °C sur l''envers, pas de sèche-linge, repassage doux sur l''envers.'
      || E'\n\nArticle de démonstration (données de test).';
    insert into public.products (category_id, slug, name, description, product_kind, position, status, published_at,
                                 price_fcfa, promo_price_fcfa, promo_starts_at, promo_ends_at, is_test)
    values (v_cat, 'test-t-shirt-' || p.n, p.name, v_desc, 'textile', 100 + p.n, 'published',
            now() - make_interval(hours => (20 - p.n) * 36),
            p.price, p.promo,
            case when p.promo is not null then now() - interval '1 day' end,
            case when p.promo_days is not null then now() + make_interval(days => p.promo_days) end,
            true)
    returning id into v_pid;
    v_created := v_created + 1;
    -- Stock global de démonstration (D73) : 12 à 34 pièces, seuil d'alerte 3.
    v_on_hand := 12 + (p.n * 7) % 23;
    insert into public.product_stock (product_id, on_hand, reorder_threshold) values (v_pid, v_on_hand, 3)
    on conflict (product_id) do update set on_hand = excluded.on_hand, reorder_threshold = excluded.reorder_threshold;
    insert into public.stock_movements (product_id, kind, quantity, on_hand_after, reserved_after, note, actor_id)
    values (v_pid, 'receipt', v_on_hand, v_on_hand, 0, 'Stock de démonstration (données de test)', null);

    v_sizes := case p.gamme
      when 'enfant' then array['4 ans', '6 ans', '8 ans', '10 ans', '12 ans']
      when 'oversize' then array['M', 'L', 'XL', 'XXL']
      else array['S', 'M', 'L', 'XL', 'XXL'] end;
    v_pos := 0;
    v_media := 0;
    -- Trois photos générales.
    for v_img in 1..3 loop
      v_path := 'products/' || v_pid || '/test-' || v_img || '.webp';
      insert into public.product_media (product_id, kind, path, alt_text, position, created_by)
      values (v_pid, 'photo', v_path, p.name || ', vue ' || v_img, v_media, null);
      v_uploads := v_uploads || jsonb_build_object('path', v_path, 'image', v_img);
      v_media := v_media + 1;
    end loop;

    foreach v_color in array p.colors loop
      v_hex := v_colors ->> v_color;
      v_code := v_codes ->> v_color;
      v_first_of_color := null;
      foreach v_size in array v_sizes loop
        insert into public.product_variants (product_id, sku, size, color_name, color_hex, material, availability,
                                             position, price_fcfa, promo_price_fcfa, created_by)
        values (v_pid,
                'TST-' || lpad(p.n::text, 2, '0') || '-' || v_code || '-' || upper(replace(replace(v_size, ' ans', 'A'), ' ', '')),
                v_size, v_color, v_hex,
                case p.gamme when 'oversize' then '100 % coton, 220 g/m²' when 'enfant' then '100 % coton peigné, 160 g/m²'
                             else '100 % coton peigné, 180 g/m²' end,
                -- Une combinaison indisponible sur un article sur cinq, pour voir l'affichage.
                case when p.n % 5 = 0 and v_pos = 1 then 'unavailable' else 'available' end::public.variant_availability,
                v_pos,
                case when v_size = 'XXL' then p.price + 500 end,
                case when v_size = 'XXL' and p.promo is not null then p.promo + 500 end,
                null)
        returning id into v_vid;
        v_first_of_color := coalesce(v_first_of_color, v_vid);
        v_pos := v_pos + 1;
      end loop;
      -- Deux photos par couleur.
      for v_img in 1..2 loop
        v_path := 'products/' || v_pid || '/test-' || v_code || '-' || v_img || '.webp';
        insert into public.product_media (product_id, variant_id, kind, path, alt_text, position, created_by)
        values (v_pid, v_first_of_color, 'photo', v_path, p.name || ', ' || lower(v_color) || ', vue ' || v_img, v_media, null);
        v_uploads := v_uploads || jsonb_build_object('path', v_path, 'image', 1 + (v_media % 3));
        v_media := v_media + 1;
      end loop;
    end loop;
  end loop;

  return jsonb_build_object('created', v_created, 'uploads', v_uploads);
end;
$$;

-- L'ancien stock par variante n'est plus lu nulle part.
drop table public.stock_levels;
