-- Lot P2-B (maquettes P2B validées le 17/12/2026 : « tout est validé », décision D101) :
--   C8  prix d'achat par article (par taille facultatif), coût gardé sur chaque ligne vendue, marge ;
--   C10 fournisseurs, réceptions avec fournisseur, coût unitaire, facture ; prix d'achat au coût moyen pondéré ;
--   C9  dépenses (catégories modifiables, annulation avec motif) ; bénéfice = ventes terminées − coût − dépenses.
-- Coûts, marges, bénéfice : permission « Statistiques financières » (stats.finance), jamais lisibles par les clients.
-- Dépenses : nouvelle permission « Dépenses » (expenses.manage), Administrateur et Gérant(e).
-- Ventes antérieures (sans coût) : elles prennent le premier prix d'achat saisi pour l'article (ou la taille).

-- -----------------------------------------------------------------------------
-- 0. Permission « Dépenses »
-- -----------------------------------------------------------------------------
insert into public.permissions (code, module, description) values
  ('expenses.manage', 'statistiques', 'Saisir, consulter et annuler les dépenses de la boutique')
on conflict (code) do nothing;
insert into public.role_permissions (role_id, permission_code)
select r.id, 'expenses.manage' from public.roles r where r.code in ('super_admin', 'manager')
on conflict do nothing;

insert into private.setting_specs (key, kind, is_public, label) values
  ('stats.margin_drop_pts', 'integer', true, 'Marge brute à surveiller si elle baisse de plus de (points)')
on conflict (key) do nothing;
insert into public.app_settings (key, value, is_public) values ('stats.margin_drop_pts', '5', true)
on conflict (key) do nothing;

-- -----------------------------------------------------------------------------
-- 1. Prix d'achat (C8)
-- -----------------------------------------------------------------------------
create table public.product_costs (
  product_id uuid primary key references public.products (id) on delete cascade,
  cost_fcfa  integer check (cost_fcfa is null or cost_fcfa between 0 and 100000000),
  updated_at timestamptz not null default now(),
  updated_by uuid default auth.uid() references auth.users (id) on delete set null
);
comment on table public.product_costs is 'Prix d''achat de l''article (C8) : saisi, ou coût moyen pondéré après une réception.';
create table public.product_size_costs (
  product_id uuid not null references public.products (id) on delete cascade,
  size       text not null check (size = upper(btrim(size)) and char_length(size) between 1 and 12),
  cost_fcfa  integer not null check (cost_fcfa between 0 and 100000000),
  updated_at timestamptz not null default now(),
  primary key (product_id, size)
);
comment on table public.product_size_costs is 'Prix d''achat par taille (facultatif, saisi à la main ; les réceptions ne le changent pas).';
create trigger product_costs_audit after insert or update or delete on public.product_costs
  for each row execute function private.audit_row();
create trigger product_size_costs_audit after insert or update or delete on public.product_size_costs
  for each row execute function private.audit_row();
alter table public.product_costs enable row level security;
alter table public.product_size_costs enable row level security;
create policy "product_costs: stats.finance" on public.product_costs for select to authenticated
  using ((select private.has_permission('stats.finance')));
create policy "product_size_costs: stats.finance" on public.product_size_costs for select to authenticated
  using ((select private.has_permission('stats.finance')));
grant select on public.product_costs, public.product_size_costs to authenticated;

-- Coût d'une pièce : prix de la taille, sinon prix de l'article (null = inconnu).
create or replace function private.cost_for(p_product_id uuid, p_size text)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select cost_fcfa from public.product_size_costs where product_id = p_product_id and size = upper(btrim(p_size))),
                  (select cost_fcfa from public.product_costs where product_id = p_product_id));
$$;
revoke all on function private.cost_for(uuid, text) from public, anon, authenticated;

-- Coût de chaque ligne vendue, figé à la vente (jamais lisible par le client).
create table public.order_item_costs (
  order_item_id  uuid not null references public.order_items (id) on delete cascade,
  variant_id     uuid not null references public.product_variants (id) on delete restrict,
  product_id     uuid not null references public.products (id) on delete restrict,
  size           text,
  quantity       integer not null check (quantity > 0),
  unit_cost_fcfa integer check (unit_cost_fcfa is null or unit_cost_fcfa >= 0),
  primary key (order_item_id, variant_id)
);
create index order_item_costs_unknown_idx on public.order_item_costs (product_id) where unit_cost_fcfa is null;
comment on table public.order_item_costs is
  'Coût d''achat de chaque ligne vendue, gardé au moment de la vente (C8). null = coût inconnu (exclu de la marge).';
alter table public.order_item_costs enable row level security;
create policy "order_item_costs: stats.finance" on public.order_item_costs for select to authenticated
  using ((select private.has_permission('stats.finance')));
grant select on public.order_item_costs to authenticated;

create or replace function private.order_line_cost()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_product uuid;
begin
  if tg_op = 'DELETE' then
    delete from public.order_item_costs where order_item_id = old.order_item_id and variant_id = old.variant_id;
    return old;
  end if;
  if tg_op = 'UPDATE' and old.variant_id <> new.variant_id then
    delete from public.order_item_costs where order_item_id = old.order_item_id and variant_id = old.variant_id;
  end if;
  select product_id into v_product from public.product_variants where id = new.variant_id;
  insert into public.order_item_costs (order_item_id, variant_id, product_id, size, quantity, unit_cost_fcfa)
  values (new.order_item_id, new.variant_id, v_product, upper(new.size), new.quantity, private.cost_for(v_product, new.size))
  on conflict (order_item_id, variant_id) do update set quantity = excluded.quantity;
  return new;
end;
$$;
revoke all on function private.order_line_cost() from public, anon, authenticated;
create trigger order_item_lines_cost after insert or update or delete on public.order_item_lines
  for each row execute function private.order_line_cost();

-- Lignes déjà vendues : coût inconnu pour l'instant (rempli au premier prix d'achat saisi).
insert into public.order_item_costs (order_item_id, variant_id, product_id, size, quantity, unit_cost_fcfa)
select l.order_item_id, l.variant_id, v.product_id, upper(l.size), l.quantity, null
from public.order_item_lines l join public.product_variants v on v.id = l.variant_id
on conflict do nothing;

-- Premier prix d'achat connu : les lignes vendues sans coût le prennent (D101, point 4).
create or replace function private.fill_unknown_costs(p_product_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.order_item_costs c set unit_cost_fcfa = private.cost_for(c.product_id, c.size)
  where c.product_id = p_product_id and c.unit_cost_fcfa is null and private.cost_for(c.product_id, c.size) is not null;
$$;
revoke all on function private.fill_unknown_costs(uuid) from public, anon, authenticated;

-- Fiche article › Prix d'achat et marge (stats.finance).
create or replace function public.product_costs_get(p_product_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  p public.products;
  v_cost integer;
  v_promo integer;
begin
  if not private.has_permission('stats.finance') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select * into p from public.products where id = p_product_id;
  if not found then
    raise exception 'Article introuvable.' using errcode = 'P0002';
  end if;
  v_cost := (select cost_fcfa from public.product_costs where product_id = p.id);
  v_promo := case when p.promo_price_fcfa is not null and (p.promo_starts_at is null or p.promo_starts_at <= now())
                       and (p.promo_ends_at is null or p.promo_ends_at > now()) then p.promo_price_fcfa end;
  return jsonb_build_object(
    'product_id', p.id,
    'price_fcfa', p.price_fcfa,
    'promo_price_fcfa', v_promo,
    'cost_fcfa', v_cost,
    'updated_at', (select updated_at from public.product_costs where product_id = p.id),
    'can_edit', private.has_permission('catalog.manage'),
    'on_hand', coalesce((select on_hand from public.product_stock where product_id = p.id), 0),
    'sizes', coalesce((
      with s as (
        select upper(size) as size, min(position) as pos,
               (array_agg(price_fcfa order by position) filter (where price_fcfa is not null))[1] as price
        from public.product_variants where product_id = p.id and archived_at is null and size is not null
        group by upper(size)
      )
      select jsonb_agg(jsonb_build_object('size', s.size, 'price_fcfa', coalesce(s.price, p.price_fcfa),
                                          'cost_fcfa', (select cost_fcfa from public.product_size_costs c
                                                        where c.product_id = p.id and c.size = s.size))
                       order by s.pos)
      from s), '[]'),
    'unknown_sold', (select coalesce(sum(quantity), 0) from public.order_item_costs
                     where product_id = p.id and unit_cost_fcfa is null),
    'receipts', coalesce((select jsonb_agg(r order by r.created_at desc) from (
      select sr.created_at, sr.quantity, sr.unit_cost_fcfa, s.name as supplier
      from public.stock_receipts sr left join public.suppliers s on s.id = sr.supplier_id
      where sr.product_id = p.id order by sr.created_at desc limit 5) r), '[]')
  );
end;
$$;

-- Enregistre le prix d'achat (vide = inconnu) et les prix par taille ({"XL": 2800} ; vide = celui de l'article).
create or replace function public.product_costs_save(p_product_id uuid, p_cost integer, p_size_costs jsonb default '{}')
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_key text;
  v_val text;
begin
  if not (private.has_permission('stats.finance') and private.has_permission('catalog.manage')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.products where id = p_product_id) then
    raise exception 'Article introuvable.' using errcode = 'P0002';
  end if;
  if p_cost is not null and (p_cost < 0 or p_cost > 100000000) then
    raise exception 'Prix d''achat invalide.' using errcode = '22023';
  end if;
  if jsonb_typeof(coalesce(p_size_costs, '{}')) <> 'object' then
    raise exception 'Prix par taille invalides.' using errcode = '22023';
  end if;
  insert into public.product_costs (product_id, cost_fcfa) values (p_product_id, p_cost)
  on conflict (product_id) do update set cost_fcfa = excluded.cost_fcfa, updated_at = now(), updated_by = auth.uid()
  where public.product_costs.cost_fcfa is distinct from excluded.cost_fcfa;
  for v_key, v_val in select key, value #>> '{}' from jsonb_each(coalesce(p_size_costs, '{}')) loop
    if nullif(btrim(coalesce(v_val, '')), '') is null then
      delete from public.product_size_costs where product_id = p_product_id and size = upper(btrim(v_key));
    elsif v_val !~ '^\d{1,9}$' then
      raise exception 'Prix d''achat de la taille % invalide.', v_key using errcode = '22023';
    else
      insert into public.product_size_costs (product_id, size, cost_fcfa) values (p_product_id, upper(btrim(v_key)), v_val::integer)
      on conflict (product_id, size) do update set cost_fcfa = excluded.cost_fcfa, updated_at = now()
      where public.product_size_costs.cost_fcfa <> excluded.cost_fcfa;
    end if;
  end loop;
  perform private.fill_unknown_costs(p_product_id);
  return public.product_costs_get(p_product_id);
end;
$$;

-- -----------------------------------------------------------------------------
-- 2. Fournisseurs et réceptions (C10)
-- -----------------------------------------------------------------------------
create table public.suppliers (
  id         uuid primary key default gen_random_uuid(),
  name       text not null check (char_length(btrim(name)) between 1 and 80),
  phone      text check (phone is null or char_length(phone) <= 30),
  city       text check (city is null or char_length(city) <= 60),
  note       text check (note is null or char_length(note) <= 500),
  active     boolean not null default true,
  created_by uuid default auth.uid() references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index suppliers_name_idx on public.suppliers (lower(btrim(name)));
create trigger suppliers_updated_at before update on public.suppliers for each row execute function private.set_updated_at();
create trigger suppliers_audit after insert or update or delete on public.suppliers for each row execute function private.audit_row();
alter table public.suppliers enable row level security;
create policy "suppliers: lecture stock.read" on public.suppliers for select to authenticated
  using ((select private.has_permission('stock.read')));
grant select on public.suppliers to authenticated;

create table public.stock_receipts (
  id             uuid primary key default gen_random_uuid(),
  product_id     uuid not null references public.products (id) on delete cascade,
  supplier_id    uuid references public.suppliers (id) on delete set null,
  quantity       integer not null check (quantity > 0),
  unit_cost_fcfa integer check (unit_cost_fcfa is null or unit_cost_fcfa between 0 and 100000000),
  cost_before    integer,
  cost_after     integer,
  invoice_ref    text check (invoice_ref is null or char_length(invoice_ref) <= 60),
  invoice_path   text check (invoice_path is null or invoice_path ~ '^invoices/[A-Za-z0-9._-]+$'),
  note           text,
  created_by     uuid default auth.uid() references auth.users (id) on delete set null,
  created_at     timestamptz not null default now()
);
create index stock_receipts_product_idx on public.stock_receipts (product_id, created_at desc);
create index stock_receipts_supplier_idx on public.stock_receipts (supplier_id, created_at desc);
create trigger stock_receipts_audit after insert or update or delete on public.stock_receipts
  for each row execute function private.audit_row();
alter table public.stock_receipts enable row level security;
-- Lecture par les fonctions seulement (le coût n'est montré qu'avec stats.finance).

-- Factures et justificatifs : bucket privé, invoices/<fichier> (stock.manage), expenses/<fichier> (expenses.manage).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('finance-docs', 'finance-docs', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;
create policy "finance-docs: dépôt" on storage.objects for insert to authenticated
  with check (bucket_id = 'finance-docs'
              and (((storage.foldername(name))[1] = 'invoices' and (select private.has_permission('stock.manage')))
                   or ((storage.foldername(name))[1] = 'expenses' and (select private.has_permission('expenses.manage')))));
create policy "finance-docs: lecture" on storage.objects for select to authenticated
  using (bucket_id = 'finance-docs'
         and (((storage.foldername(name))[1] = 'invoices'
               and ((select private.has_permission('stock.manage')) or (select private.has_permission('stats.finance'))))
              or ((storage.foldername(name))[1] = 'expenses' and (select private.has_permission('expenses.manage')))));

-- Réception : fournisseur, coût unitaire (stats.finance), facture. Le prix d'achat devient le coût moyen pondéré :
-- (stock avant × prix avant + quantité × coût) ÷ (stock avant + quantité), arrondi au franc.
drop function if exists public.stock_receive(uuid, integer, text);
create or replace function public.stock_receive(
  p_product_id uuid,
  p_quantity integer,
  p_note text default null,
  p_supplier_id uuid default null,
  p_unit_cost integer default null,
  p_invoice_ref text default null,
  p_invoice_path text default null
)
returns public.product_stock
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_product uuid := private.product_of(p_product_id);
  v_before integer;
  v_old integer;
  v_new integer;
  v_row public.product_stock;
begin
  if not private.has_permission('stock.manage') then
    raise exception 'Permission stock.manage requise.' using errcode = '42501';
  end if;
  if p_quantity is null or p_quantity <= 0 or p_quantity > 100000 then
    raise exception 'Indiquez une quantité reçue entre 1 et 100 000.' using errcode = '22023';
  end if;
  if p_unit_cost is not null then
    if not private.has_permission('stats.finance') then
      raise exception 'Le coût d''achat demande la permission « Statistiques financières ».' using errcode = '42501';
    end if;
    if p_unit_cost < 0 or p_unit_cost > 100000000 then
      raise exception 'Coût unitaire invalide.' using errcode = '22023';
    end if;
  end if;
  if p_supplier_id is not null and not exists (select 1 from public.suppliers where id = p_supplier_id) then
    raise exception 'Fournisseur introuvable.' using errcode = 'P0002';
  end if;
  if p_invoice_path is not null and p_invoice_path !~ '^invoices/[A-Za-z0-9._-]+$' then
    raise exception 'Photo de facture invalide.' using errcode = '22023';
  end if;
  v_before := greatest(0, (private.stock_lock(v_product)).on_hand);
  v_old := (select cost_fcfa from public.product_costs where product_id = v_product);
  v_row := private.stock_apply(v_product, 'receipt', p_quantity, 0,
             coalesce(nullif(btrim(p_note), ''),
                      'Réception' || coalesce(' · ' || (select name from public.suppliers where id = p_supplier_id), '')), null);
  if p_unit_cost is not null then
    v_new := case when v_old is null or v_before = 0 then p_unit_cost
                  else round((v_before::numeric * v_old + p_quantity::numeric * p_unit_cost) / (v_before + p_quantity))::integer end;
    insert into public.product_costs (product_id, cost_fcfa) values (v_product, v_new)
    on conflict (product_id) do update set cost_fcfa = excluded.cost_fcfa, updated_at = now(), updated_by = auth.uid();
    perform private.fill_unknown_costs(v_product);
  end if;
  insert into public.stock_receipts (product_id, supplier_id, quantity, unit_cost_fcfa, cost_before, cost_after,
                                     invoice_ref, invoice_path, note)
  values (v_product, p_supplier_id, p_quantity, p_unit_cost, v_old, coalesce(v_new, v_old),
          nullif(btrim(p_invoice_ref), ''), p_invoice_path, nullif(btrim(p_note), ''));
  return v_row;
end;
$$;

create or replace function public.suppliers_list(p_search text default null, p_include_inactive boolean default false)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_fin boolean := private.has_permission('stats.finance');
begin
  if not private.has_permission('stock.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'can_manage', private.has_permission('stock.manage'),
    'can_finance', v_fin,
    'items', coalesce((select jsonb_agg(x order by x.active desc, x.last_at desc nulls last, x.name) from (
      select s.id, s.name, s.phone, s.city, s.note, s.active,
             (select count(*) from public.stock_receipts r where r.supplier_id = s.id) as receipts,
             (select max(created_at) from public.stock_receipts r where r.supplier_id = s.id) as last_at,
             case when v_fin then (select coalesce(sum(r.quantity * r.unit_cost_fcfa), 0) from public.stock_receipts r
                                   where r.supplier_id = s.id and r.unit_cost_fcfa is not null) end as total_fcfa
      from public.suppliers s
      where (p_include_inactive or s.active)
        and (nullif(btrim(p_search), '') is null
             or s.name ilike '%' || btrim(p_search) || '%' or s.city ilike '%' || btrim(p_search) || '%'
             or s.phone ilike '%' || btrim(p_search) || '%')) x), '[]')
  );
end;
$$;

create or replace function public.supplier_save(
  p_id uuid, p_name text, p_phone text default null, p_city text default null, p_note text default null,
  p_active boolean default true
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if not private.has_permission('stock.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_name, ''))) not between 1 and 80 then
    raise exception 'Nom du fournisseur : 1 à 80 caractères.' using errcode = '22023';
  end if;
  if char_length(coalesce(p_note, '')) > 500 then
    raise exception 'Note : 500 caractères au plus.' using errcode = '22023';
  end if;
  if exists (select 1 from public.suppliers where lower(btrim(name)) = lower(btrim(p_name)) and id is distinct from p_id) then
    raise exception 'Un fournisseur porte déjà ce nom.' using errcode = '22023';
  end if;
  if p_id is null then
    insert into public.suppliers (name, phone, city, note, active)
    values (btrim(p_name), nullif(btrim(p_phone), ''), nullif(btrim(p_city), ''), nullif(btrim(p_note), ''), coalesce(p_active, true))
    returning id into v_id;
  else
    update public.suppliers set name = btrim(p_name), phone = nullif(btrim(p_phone), ''), city = nullif(btrim(p_city), ''),
                                note = nullif(btrim(p_note), ''), active = coalesce(p_active, true)
    where id = p_id returning id into v_id;
    if v_id is null then
      raise exception 'Fournisseur introuvable.' using errcode = 'P0002';
    end if;
  end if;
  return v_id;
end;
$$;

-- Historique des achats : par fournisseur et/ou article, sur une période. Coûts seulement avec stats.finance.
create or replace function public.purchases_list(
  p_supplier_id uuid default null, p_product_id uuid default null, p_from date default null, p_to date default null,
  p_limit integer default 200
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_fin boolean := private.has_permission('stats.finance');
begin
  if not private.has_permission('stock.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (
    with r as (
      select sr.*, p.name as product_name, s.name as supplier_name
      from public.stock_receipts sr join public.products p on p.id = sr.product_id
      left join public.suppliers s on s.id = sr.supplier_id
      where (p_supplier_id is null or sr.supplier_id = p_supplier_id)
        and (p_product_id is null or sr.product_id = p_product_id)
        and (p_from is null or sr.created_at >= p_from::timestamp at time zone 'Africa/Ouagadougou')
        and (p_to is null or sr.created_at < (p_to + 1)::timestamp at time zone 'Africa/Ouagadougou')
    )
    select jsonb_build_object(
      'can_finance', v_fin,
      'pieces', coalesce((select sum(quantity) from r), 0),
      'total_fcfa', case when v_fin then (select coalesce(sum(quantity * unit_cost_fcfa), 0) from r where unit_cost_fcfa is not null) end,
      'avg_cost_fcfa', case when v_fin then (select round(sum(quantity * unit_cost_fcfa)::numeric / nullif(sum(quantity), 0))
                                              from r where unit_cost_fcfa is not null) end,
      'items', coalesce((select jsonb_agg(jsonb_build_object(
          'id', x.id, 'created_at', x.created_at, 'product_id', x.product_id, 'product_name', x.product_name,
          'thumb', private.product_thumb(x.product_id), 'supplier_id', x.supplier_id, 'supplier_name', x.supplier_name,
          'quantity', x.quantity, 'invoice_ref', x.invoice_ref, 'invoice_path', x.invoice_path,
          'unit_cost_fcfa', case when v_fin then x.unit_cost_fcfa end,
          'total_fcfa', case when v_fin then x.quantity * x.unit_cost_fcfa end,
          'cost_after', case when v_fin then x.cost_after end) order by x.created_at desc)
        from (select * from r order by created_at desc limit least(greatest(coalesce(p_limit, 200), 1), 1000)) x), '[]')
    )
  );
end;
$$;

-- -----------------------------------------------------------------------------
-- 3. Dépenses (C9)
-- -----------------------------------------------------------------------------
create table public.expense_categories (
  id         uuid primary key default gen_random_uuid(),
  name       text not null check (char_length(btrim(name)) between 1 and 40),
  position   integer not null default 0,
  active     boolean not null default true,
  created_at timestamptz not null default now()
);
create unique index expense_categories_name_idx on public.expense_categories (lower(btrim(name)));
create trigger expense_categories_audit after insert or update or delete on public.expense_categories
  for each row execute function private.audit_row();
alter table public.expense_categories enable row level security;
create policy "expense_categories: lecture" on public.expense_categories for select to authenticated
  using ((select private.has_permission('expenses.manage')) or (select private.has_permission('stats.finance')));
grant select on public.expense_categories to authenticated;
insert into public.expense_categories (name, position) values
  ('Loyer', 1), ('Transport et livraison', 2), ('Emballage', 3), ('Publicité', 4), ('Salaires', 5),
  ('Électricité et Internet', 6), ('Autre', 7)
on conflict do nothing;

create table public.expenses (
  id            uuid primary key default gen_random_uuid(),
  spent_on      date not null,
  amount_fcfa   integer not null check (amount_fcfa between 1 and 100000000),
  category_id   uuid not null references public.expense_categories (id) on delete restrict,
  method        text not null check (method in ('cash', 'orange_money', 'moov_money', 'transfer')),
  note          text check (note is null or char_length(note) <= 200),
  proof_path    text check (proof_path is null or proof_path ~ '^expenses/[A-Za-z0-9._-]+$'),
  cancelled_at  timestamptz,
  cancel_reason text check (cancel_reason is null or char_length(cancel_reason) between 1 and 200),
  cancelled_by  uuid references auth.users (id) on delete set null,
  created_by    uuid default auth.uid() references auth.users (id) on delete set null,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  check ((cancelled_at is null) = (cancel_reason is null))
);
create index expenses_spent_on_idx on public.expenses (spent_on desc);
create trigger expenses_updated_at before update on public.expenses for each row execute function private.set_updated_at();
create trigger expenses_audit after insert or update or delete on public.expenses for each row execute function private.audit_row();
alter table public.expenses enable row level security;
create policy "expenses: lecture" on public.expenses for select to authenticated
  using ((select private.has_permission('expenses.manage')));
grant select on public.expenses to authenticated;


create or replace function public.expense_categories_list()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not (private.has_permission('expenses.manage') or private.has_permission('stats.finance')) then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'active', active,
                                     'used', exists (select 1 from public.expenses e where e.category_id = c.id))
                                     order by position, name)
                   from public.expense_categories c), '[]');
end;
$$;

-- Catégories : [{id?, name, active}] dans l'ordre voulu. Une catégorie utilisée ne se supprime pas (désactivée).
create or replace function public.expense_categories_save(p_items jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v jsonb;
  v_pos integer := 0;
  v_keep uuid[] := '{}';
  v_id uuid;
begin
  if not private.has_permission('expenses.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 or jsonb_array_length(p_items) > 30 then
    raise exception 'Gardez entre 1 et 30 catégories.' using errcode = '22023';
  end if;
  for v in select * from jsonb_array_elements(p_items) loop
    v_pos := v_pos + 1;
    if char_length(btrim(coalesce(v ->> 'name', ''))) not between 1 and 40 then
      raise exception 'Nom de catégorie : 1 à 40 caractères.' using errcode = '22023';
    end if;
    v_id := nullif(v ->> 'id', '')::uuid;
    if v_id is not null and exists (select 1 from public.expense_categories where id = v_id) then
      update public.expense_categories set name = btrim(v ->> 'name'), position = v_pos,
             active = coalesce((v ->> 'active')::boolean, true)
      where id = v_id and (name, position, active) is distinct from (btrim(v ->> 'name'), v_pos, coalesce((v ->> 'active')::boolean, true));
    else
      insert into public.expense_categories (name, position, active)
      values (btrim(v ->> 'name'), v_pos, coalesce((v ->> 'active')::boolean, true)) returning id into v_id;
    end if;
    v_keep := v_keep || v_id;
  end loop;
  update public.expense_categories set active = false
  where id <> all (v_keep) and active and exists (select 1 from public.expenses e where e.category_id = expense_categories.id);
  delete from public.expense_categories c
  where id <> all (v_keep) and not exists (select 1 from public.expenses e where e.category_id = c.id);
  return public.expense_categories_list();
exception when unique_violation then
  raise exception 'Deux catégories portent le même nom.' using errcode = '22023';
end;
$$;

create or replace function public.expenses_list(
  p_from date default null, p_to date default null, p_category_id uuid default null, p_method text default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('expenses.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (
    with e as (
      select x.*, c.name as category
      from public.expenses x join public.expense_categories c on c.id = x.category_id
      where (p_from is null or x.spent_on >= p_from) and (p_to is null or x.spent_on <= p_to)
        and (p_category_id is null or x.category_id = p_category_id) and (p_method is null or x.method = p_method)
    ), live as (select * from e where cancelled_at is null)
    select jsonb_build_object(
      'total_fcfa', (select coalesce(sum(amount_fcfa), 0) from live),
      'count', (select count(*) from live),
      'cancelled', (select count(*) from e where cancelled_at is not null),
      'by_category', coalesce((select jsonb_agg(jsonb_build_object('name', category, 'amount_fcfa', amount) order by amount desc)
                               from (select category, sum(amount_fcfa) as amount from live group by category) g), '[]'),
      'items', coalesce((select jsonb_agg(jsonb_build_object(
          'id', id, 'spent_on', spent_on, 'amount_fcfa', amount_fcfa, 'category_id', category_id, 'category', category,
          'method', method, 'note', note, 'proof_path', proof_path, 'created_by_name', private.person_name(created_by),
          'cancelled_at', cancelled_at, 'cancel_reason', cancel_reason, 'cancelled_by_name', private.person_name(cancelled_by))
          order by spent_on desc, created_at desc) from e), '[]')
    )
  );
end;
$$;

create or replace function public.expense_save(
  p_id uuid, p_spent_on date, p_amount integer, p_category_id uuid, p_method text,
  p_note text default null, p_proof_path text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if not private.has_permission('expenses.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_spent_on is null or p_spent_on > (now() at time zone 'Africa/Ouagadougou')::date + 1 then
    raise exception 'Date de la dépense invalide.' using errcode = '22023';
  end if;
  if p_amount is null or p_amount < 1 or p_amount > 100000000 then
    raise exception 'Indiquez un montant entre 1 et 100 000 000 F.' using errcode = '22023';
  end if;
  if not exists (select 1 from public.expense_categories where id = p_category_id and active) then
    raise exception 'Choisissez une catégorie.' using errcode = '22023';
  end if;
  if p_method is null or p_method not in ('cash', 'orange_money', 'moov_money', 'transfer') then
    raise exception 'Choisissez le moyen de paiement.' using errcode = '22023';
  end if;
  if char_length(coalesce(p_note, '')) > 200 then
    raise exception 'Note : 200 caractères au plus.' using errcode = '22023';
  end if;
  if p_proof_path is not null and p_proof_path !~ '^expenses/[A-Za-z0-9._-]+$' then
    raise exception 'Justificatif invalide.' using errcode = '22023';
  end if;
  if p_id is null then
    insert into public.expenses (spent_on, amount_fcfa, category_id, method, note, proof_path)
    values (p_spent_on, p_amount, p_category_id, p_method, nullif(btrim(p_note), ''), p_proof_path) returning id into v_id;
  else
    update public.expenses set spent_on = p_spent_on, amount_fcfa = p_amount, category_id = p_category_id, method = p_method,
                               note = nullif(btrim(p_note), ''), proof_path = p_proof_path
    where id = p_id and cancelled_at is null returning id into v_id;
    if v_id is null then
      raise exception 'Dépense introuvable ou annulée.' using errcode = 'P0002';
    end if;
  end if;
  return v_id;
end;
$$;

-- Une dépense ne se supprime pas : annulée avec un motif, elle reste visible, barrée, hors des totaux.
create or replace function public.expense_cancel(p_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('expenses.manage') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_reason, ''))) not between 1 and 200 then
    raise exception 'Indiquez le motif de l''annulation (200 caractères au plus).' using errcode = '22023';
  end if;
  update public.expenses set cancelled_at = now(), cancel_reason = btrim(p_reason), cancelled_by = auth.uid()
  where id = p_id and cancelled_at is null;
  if not found then
    raise exception 'Dépense introuvable ou déjà annulée.' using errcode = 'P0002';
  end if;
end;
$$;

-- -----------------------------------------------------------------------------
-- 4. Bénéfice (Statistiques › Bénéfice, stats.finance)
-- Ventes terminées = commandes livrées ou retirées (ou clôturées) et entièrement payées, datées du jour de la remise.
-- Marge brute = ventes d'articles (après remises) à coût connu − coût de ces articles.
-- Bénéfice = ventes terminées (frais de livraison compris) − ventes à coût inconnu − coût des articles − dépenses.
-- -----------------------------------------------------------------------------
create or replace function private.profit_period(p_from date, p_to date)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with done as (
    select o.id, o.total_fcfa, o.items_total_fcfa, o.discount_fcfa, o.delivery_fee_fcfa
    from public.orders o
    where o.status in ('delivered', 'collected', 'closed')
      and private.order_paid(o.id) >= o.total_fcfa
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
  ), k as (
    select coalesce((select sum(total_fcfa) from done), 0)::bigint as sales,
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
    'profit_fcfa', k.sales - k.unknown_sales - k.cost - k.expenses,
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
$$;
revoke all on function private.profit_period(date, date) from public, anon, authenticated;

create or replace function public.admin_profit(p_from date, p_to date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_days integer;
begin
  if not private.has_permission('stats.finance') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 3660 then
    raise exception 'Période invalide.' using errcode = '22023';
  end if;
  v_days := p_to - p_from + 1;
  return jsonb_build_object(
    'from', p_from, 'to', p_to, 'prev_from', p_from - v_days, 'prev_to', p_from - 1,
    'margin_drop_pts', private.setting_int('stats.margin_drop_pts', 5),
    'current', private.profit_period(p_from, p_to),
    'previous', private.profit_period(p_from - v_days, p_from - 1)
  );
end;
$$;

-- -----------------------------------------------------------------------------
-- 5. Droits, journal
-- -----------------------------------------------------------------------------
revoke all on function public.product_costs_get(uuid) from public, anon;
revoke all on function public.product_costs_save(uuid, integer, jsonb) from public, anon;
revoke all on function public.stock_receive(uuid, integer, text, uuid, integer, text, text) from public, anon;
revoke all on function public.suppliers_list(text, boolean) from public, anon;
revoke all on function public.supplier_save(uuid, text, text, text, text, boolean) from public, anon;
revoke all on function public.purchases_list(uuid, uuid, date, date, integer) from public, anon;
revoke all on function public.expense_categories_list() from public, anon;
revoke all on function public.expense_categories_save(jsonb) from public, anon;
revoke all on function public.expenses_list(date, date, uuid, text) from public, anon;
revoke all on function public.expense_save(uuid, date, integer, uuid, text, text, text) from public, anon;
revoke all on function public.expense_cancel(uuid, text) from public, anon;
revoke all on function public.admin_profit(date, date) from public, anon;
grant execute on function public.product_costs_get(uuid) to authenticated;
grant execute on function public.product_costs_save(uuid, integer, jsonb) to authenticated;
grant execute on function public.stock_receive(uuid, integer, text, uuid, integer, text, text) to authenticated;
grant execute on function public.suppliers_list(text, boolean) to authenticated;
grant execute on function public.supplier_save(uuid, text, text, text, text, boolean) to authenticated;
grant execute on function public.purchases_list(uuid, uuid, date, date, integer) to authenticated;
grant execute on function public.expense_categories_list() to authenticated;
grant execute on function public.expense_categories_save(jsonb) to authenticated;
grant execute on function public.expenses_list(date, date, uuid, text) to authenticated;
grant execute on function public.expense_save(uuid, date, integer, uuid, text, text, text) to authenticated;
grant execute on function public.expense_cancel(uuid, text) to authenticated;
grant execute on function public.admin_profit(date, date) to authenticated;

create or replace function private.audit_entity_label(p_entity text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case p_entity
    when 'public.orders' then 'Commandes'
    when 'public.payments' then 'Paiements'
    when 'public.payment_proofs' then 'Captures de paiement'
    when 'public.cash_handovers' then 'Remises de caisse'
    when 'public.products' then 'Articles'
    when 'public.product_variants' then 'Couleurs et tailles'
    when 'public.product_media' then 'Photos'
    when 'public.product_stock' then 'Stock'
    when 'public.stock_levels' then 'Stock'
    when 'public.categories' then 'Catégories'
    when 'public.promotions' then 'Promotions'
    when 'public.promo_codes' then 'Codes promo'
    when 'public.announcements' then 'Annonces'
    when 'public.home_banners' then 'Bannières'
    when 'public.size_guides' then 'Guides des tailles'
    when 'public.product_reviews' then 'Avis'
    when 'public.return_requests' then 'Retours'
    when 'public.change_requests' then 'Demandes de modification'
    when 'public.app_settings' then 'Paramètres'
    when 'public.notification_templates' then 'Modèles de notification'
    when 'public.profiles' then 'Comptes'
    when 'public.user_roles' then 'Rôles des membres'
    when 'public.roles' then 'Rôles'
    when 'public.role_permissions' then 'Permissions des rôles'
    when 'public.loyalty_ledger' then 'Points de fidélité'
    when 'public.admin_email_templates' then 'Modèles d''e-mails'
    when 'public.client_email_templates' then 'Modèles d''e-mails clients'
    when 'public.customer_notes' then 'Notes sur les clients'
    when 'public.product_costs' then 'Prix d''achat'
    when 'public.product_size_costs' then 'Prix d''achat par taille'
    when 'public.suppliers' then 'Fournisseurs'
    when 'public.stock_receipts' then 'Réceptions'
    when 'public.expenses' then 'Dépenses'
    when 'public.expense_categories' then 'Catégories de dépenses'
    else replace(p_entity, 'public.', '')
  end;
$$;
