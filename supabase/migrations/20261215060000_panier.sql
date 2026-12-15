-- =============================================================================
-- Jalon 6 · Lot 6.3 — Panier
-- Un panier par client (ses lignes). Une ligne = un article + une création figée (version) ou un
-- modèle publié (D12 « Commander »), la répartition des quantités par variante (tailles, M3) et la
-- technique retenue pour chaque zone imprimée (M1). Écriture uniquement par RPC : chaque ajout ou
-- modification est validé par le calcul de devis serveur (compute_quote). Le prix n'est jamais
-- stocké dans le panier : il est recalculé à l'affichage avec la grille en vigueur.
-- =============================================================================

create table public.cart_items (
  id                  uuid primary key default gen_random_uuid(),
  owner_id            uuid not null default auth.uid() references auth.users (id) on delete cascade,
  product_id          uuid not null references public.products (id) on delete cascade,
  creation_version_id uuid references public.creation_versions (id) on delete cascade,
  template_version_id uuid references public.template_versions (id) on delete cascade,
  title               text not null check (char_length(title) between 1 and 120),
  techniques          jsonb not null default '{}' check (jsonb_typeof(techniques) = 'object'),
  -- Heure réelle d'ajout (ordre d'affichage stable même dans une seule transaction).
  created_at          timestamptz not null default clock_timestamp(),
  updated_at          timestamptz not null default now(),
  check (num_nonnulls(creation_version_id, template_version_id) = 1),
  unique (id, product_id)
);
comment on table public.cart_items is
  'Panier (lot 6.3) : création figée ou modèle, techniques par zone. Prix recalculé à l''affichage.';
create index cart_items_owner_idx on public.cart_items (owner_id, created_at);

create table public.cart_item_lines (
  cart_item_id uuid not null,
  product_id   uuid not null,
  variant_id   uuid not null,
  quantity     integer not null check (quantity between 1 and 100000),
  primary key (cart_item_id, variant_id),
  foreign key (cart_item_id, product_id) references public.cart_items (id, product_id) on delete cascade,
  foreign key (product_id, variant_id) references public.product_variants (product_id, id) on delete cascade
);

create trigger cart_items_updated_at before update on public.cart_items
  for each row execute function private.set_updated_at();

alter table public.cart_items enable row level security;
alter table public.cart_item_lines enable row level security;
create policy "panier: lecture propre" on public.cart_items for select to authenticated
  using (owner_id = (select auth.uid()));
create policy "panier: suppression propre" on public.cart_items for delete to authenticated
  using (owner_id = (select auth.uid()));
create policy "panier: lignes propres" on public.cart_item_lines for select to authenticated
  using (exists (select 1 from public.cart_items i where i.id = cart_item_id and i.owner_id = (select auth.uid())));
revoke all on public.cart_items, public.cart_item_lines from anon, authenticated;
grant select, delete on public.cart_items to authenticated;
grant select on public.cart_item_lines to authenticated;

-- Écrit les quantités et les techniques résolues d'une ligne à partir d'un devis validé.
create or replace function private.cart_store(p_item uuid, p_product uuid, p_quote jsonb)
returns void
language plpgsql
set search_path = ''
as $$
begin
  delete from public.cart_item_lines where cart_item_id = p_item;
  insert into public.cart_item_lines (cart_item_id, product_id, variant_id, quantity)
  select p_item, p_product, (v ->> 'variant_id')::uuid, (v ->> 'quantity')::integer
  from jsonb_array_elements(p_quote -> 'variants') v;
  update public.cart_items
    set techniques = coalesce((select jsonb_object_agg(z ->> 'zone_code', z ->> 'technique_code')
                               from jsonb_array_elements(p_quote -> 'zones') z), '{}')
    where id = p_item;
end;
$$;
revoke all on function private.cart_store(uuid, uuid, jsonb) from public;

-- -----------------------------------------------------------------------------
-- add_to_cart : création (sa dernière version enregistrée) ou version de modèle publiée.
-- -----------------------------------------------------------------------------
create or replace function public.add_to_cart(
  p_product_id uuid,
  p_lines jsonb,
  p_creation_id uuid default null,
  p_template_version_id uuid default null,
  p_techniques jsonb default '{}'
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_version uuid;
  v_title text;
  v_quote jsonb;
  v_id uuid;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  if num_nonnulls(p_creation_id, p_template_version_id) <> 1 then
    raise exception 'Choisissez une création ou un modèle.' using errcode = '22023';
  end if;
  if (select count(*) from public.cart_items where owner_id = v_uid) >= 50 then
    raise exception 'Le panier est plein (50 lignes au plus).' using errcode = '22023';
  end if;
  if p_creation_id is not null then
    select current_version_id, title into v_version, v_title
    from public.creations where id = p_creation_id and owner_id = v_uid;
    if not found then
      raise exception 'Création introuvable.' using errcode = 'P0002';
    end if;
    if v_version is null then
      raise exception 'Enregistrez la création avant de l''ajouter au panier.' using errcode = '22023';
    end if;
  else
    select t.name into v_title from public.template_versions v join public.templates t on t.id = v.template_id
    where v.id = p_template_version_id;
  end if;

  -- Validation complète (article, variantes, quantités, techniques, grille) par le devis serveur.
  v_quote := public.compute_quote(p_product_id, p_lines, p_creation_version_id => v_version,
                                  p_template_version_id => p_template_version_id, p_techniques => p_techniques);

  insert into public.cart_items (owner_id, product_id, creation_version_id, template_version_id, title)
  values (v_uid, p_product_id, v_version, p_template_version_id, coalesce(v_title, 'Article'))
  returning id into v_id;
  perform private.cart_store(v_id, p_product_id, v_quote);
  return v_id;
end;
$$;
revoke all on function public.add_to_cart(uuid, jsonb, uuid, uuid, jsonb) from public, anon;
grant execute on function public.add_to_cart(uuid, jsonb, uuid, uuid, jsonb) to authenticated;

-- -----------------------------------------------------------------------------
-- update_cart_item : quantités par variante et techniques, revalidées par le devis.
-- -----------------------------------------------------------------------------
create or replace function public.update_cart_item(p_id uuid, p_lines jsonb, p_techniques jsonb default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_item public.cart_items;
  v_quote jsonb;
begin
  select * into v_item from public.cart_items where id = p_id and owner_id = auth.uid() for update;
  if not found then
    raise exception 'Ligne du panier introuvable.' using errcode = 'P0002';
  end if;
  v_quote := public.compute_quote(v_item.product_id, p_lines, p_creation_version_id => v_item.creation_version_id,
                                  p_template_version_id => v_item.template_version_id,
                                  p_techniques => coalesce(p_techniques, v_item.techniques));
  perform private.cart_store(p_id, v_item.product_id, v_quote);
end;
$$;
revoke all on function public.update_cart_item(uuid, jsonb, jsonb) from public, anon;
grant execute on function public.update_cart_item(uuid, jsonb, jsonb) to authenticated;

-- -----------------------------------------------------------------------------
-- get_cart : lignes, variantes, choix de techniques par zone et devis recalculé (ou le
-- motif pour lequel la ligne ne peut pas être chiffrée).
-- -----------------------------------------------------------------------------
create or replace function public.get_cart()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_item record;
  v_items jsonb := '[]';
  v_lines jsonb;
  v_doc jsonb;
  v_zones jsonb;
  v_quote jsonb;
  v_error text;
  v_total integer := 0;
  v_sample boolean := false;
  v_complete boolean := true;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  for v_item in
    select i.*, p.name as product_name from public.cart_items i join public.products p on p.id = i.product_id
    where i.owner_id = v_uid order by i.created_at, i.id
  loop
    select coalesce(jsonb_agg(jsonb_build_object('variant_id', l.variant_id, 'quantity', l.quantity, 'size', v.size,
             'color_name', v.color_name, 'color_hex', v.color_hex) order by v.position, v.size), '[]')
    into v_lines
    from public.cart_item_lines l join public.product_variants v on v.id = l.variant_id
    where l.cart_item_id = v_item.id;

    select document into v_doc from public.creation_versions where id = v_item.creation_version_id;
    if v_doc is null then
      select document into v_doc from public.template_versions where id = v_item.template_version_id;
    end if;
    -- Zones imprimées et techniques possibles (M1).
    select coalesce(jsonb_agg(jsonb_build_object(
             'zone_code', z ->> 'zone_code', 'zone_name', pz.name,
             'techniques', (select coalesce(jsonb_agg(jsonb_build_object('code', t.code, 'name', t.name)
                                                      order by t.position, t.code), '[]')
                            from public.zone_techniques zt join public.techniques t on t.code = zt.technique_code
                            where zt.zone_id = pz.id and t.active))), '[]')
    into v_zones
    from jsonb_array_elements(coalesce(v_doc -> 'zones', '[]')) z
    left join public.personalization_zones pz on pz.id = (z ->> 'zone_id')::uuid
    where exists (select 1 from jsonb_array_elements(coalesce(z -> 'elements', '[]')) e
                  where coalesce((e ->> 'visible')::boolean, true));

    v_quote := null;
    v_error := null;
    begin
      v_quote := public.compute_quote(v_item.product_id,
        (select coalesce(jsonb_agg(jsonb_build_object('variant_id', l.variant_id, 'quantity', l.quantity)), '[]')
         from public.cart_item_lines l where l.cart_item_id = v_item.id),
        p_creation_version_id => v_item.creation_version_id, p_template_version_id => v_item.template_version_id,
        p_techniques => v_item.techniques);
      v_total := v_total + (v_quote ->> 'total_fcfa')::integer;
      v_sample := v_sample or coalesce((v_quote #>> '{rule_set,is_sample}')::boolean, false);
    exception when sqlstate '22023' or sqlstate 'P0002' or sqlstate '55000' then
      v_error := sqlerrm;
      v_complete := false;
    end;

    v_items := v_items || jsonb_build_object(
      'id', v_item.id, 'product_id', v_item.product_id, 'product_name', v_item.product_name, 'title', v_item.title,
      'creation_version_id', v_item.creation_version_id, 'template_version_id', v_item.template_version_id,
      'techniques', v_item.techniques, 'lines', v_lines, 'zones', v_zones, 'quote', v_quote, 'error', v_error);
  end loop;
  return jsonb_build_object('items', v_items, 'total_fcfa', v_total, 'is_sample', v_sample,
                            'complete', v_complete and jsonb_array_length(v_items) > 0);
end;
$$;
revoke all on function public.get_cart() from public, anon;
grant execute on function public.get_cart() to authenticated;

