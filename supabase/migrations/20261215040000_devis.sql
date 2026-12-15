-- =============================================================================
-- Jalon 6 · Lot 6.2 — Devis serveur (ADR-008)
-- Le prix est TOUJOURS calculé par la base, avec la grille active : le téléphone et le site
-- n'envoient que l'article, les quantités par variante (tailles, M3), la création (ou le modèle)
-- et les techniques choisies (M1). Un devis enregistré est figé (entrée résolue + résultat +
-- grille) et daté (validité M5) : recalculé avec la même grille, il donne le même prix.
--
-- Règles de calcul (provisoires tant que l'atelier n'a pas confirmé, cf. JALON_06_PLAN.md) :
--   prix unitaire  = prix de base (variante > article > général)
--                  + pour chaque zone imprimée : surface (FCFA/cm² × mesure M2) + forfait de zone
--                    + suppléments selon le contenu (M4), au plus un par type d'élément ;
--   préparation    = une fois par technique utilisée sur la ligne ;
--   remise         = palier de quantité le plus élevé atteint, sur les articles (pas la préparation) ;
--   minimum        = montant minimal d'une ligne ; arrondi au franc près, composant par composant.
-- La règle la plus précise l'emporte (variante > article > zone > technique), puis la position.
-- =============================================================================

-- Règle applicable la plus précise pour un type et un contexte.
create or replace function private.pricing_pick(
  p_set uuid, p_kind public.pricing_rule_kind, p_product uuid, p_variant uuid,
  p_technique text, p_zone text, p_element text
)
returns public.pricing_rules
language sql
stable
set search_path = ''
as $$
  select r.* from public.pricing_rules r
  where r.rule_set_id = p_set and r.kind = p_kind
    and (r.product_id is null or r.product_id = p_product)
    and (r.variant_id is null or r.variant_id = p_variant)
    and (r.technique_code is null or r.technique_code = p_technique)
    and (r.zone_code is null or r.zone_code = p_zone)
    and (r.element_type is null or r.element_type = p_element)
  order by (r.variant_id is not null) desc, (r.product_id is not null) desc, (r.zone_code is not null) desc,
           (r.technique_code is not null) desc, r.position, r.id
  limit 1;
$$;

-- Surface (cm²) de la boîte englobante des éléments visibles d'une zone (rotation comprise),
-- limitée à la zone. Les boîtes sont normalisées (centre x, y ; largeur w, hauteur h ; 0..1).
create or replace function private.design_area_cm2(p_zone jsonb)
returns numeric
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_w numeric := (p_zone ->> 'width_mm')::numeric;
  v_h numeric := (p_zone ->> 'height_mm')::numeric;
  v_e jsonb;
  v_cx numeric; v_cy numeric; v_bw numeric; v_bh numeric; v_r double precision; v_hx numeric; v_hy numeric;
  v_x0 numeric; v_y0 numeric; v_x1 numeric; v_y1 numeric;
begin
  for v_e in select e from jsonb_array_elements(coalesce(p_zone -> 'elements', '[]')) e
             where coalesce((e ->> 'visible')::boolean, true) loop
    v_cx := (v_e #>> '{box,x}')::numeric * v_w;
    v_cy := (v_e #>> '{box,y}')::numeric * v_h;
    v_bw := (v_e #>> '{box,w}')::numeric * v_w;
    v_bh := (v_e #>> '{box,h}')::numeric * v_h;
    v_r := radians(coalesce((v_e #>> '{box,rotation}')::double precision, 0));
    v_hx := (abs(v_bw * cos(v_r)::numeric) + abs(v_bh * sin(v_r)::numeric)) / 2;
    v_hy := (abs(v_bw * sin(v_r)::numeric) + abs(v_bh * cos(v_r)::numeric)) / 2;
    v_x0 := least(coalesce(v_x0, v_cx - v_hx), v_cx - v_hx);
    v_y0 := least(coalesce(v_y0, v_cy - v_hy), v_cy - v_hy);
    v_x1 := greatest(coalesce(v_x1, v_cx + v_hx), v_cx + v_hx);
    v_y1 := greatest(coalesce(v_y1, v_cy + v_hy), v_cy + v_hy);
  end loop;
  if v_x0 is null then
    return 0;
  end if;
  return round(greatest(least(v_x1, v_w) - greatest(v_x0, 0), 0) * greatest(least(v_y1, v_h) - greatest(v_y0, 0), 0) / 100, 2);
end;
$$;

-- Calcul pur avec une grille donnée et des techniques déjà résolues (reproductible).
-- p_lines : [{variant_id, quantity}] ; p_document : document de création (ou null : article vierge) ;
-- p_techniques : {zone_code: technique_code} pour chaque zone imprimée.
create or replace function private.quote_compute(
  p_set uuid, p_product uuid, p_lines jsonb, p_document jsonb, p_techniques jsonb
)
returns jsonb
language plpgsql
stable
set search_path = ''
as $$
declare
  v_set public.pricing_rule_sets;
  v_zone jsonb;
  v_zones jsonb := '[]';
  v_types text[];
  v_type text;
  v_code text;
  v_tech text;
  v_line jsonb;
  v_variants jsonb := '[]';
  v_variant uuid;
  v_qty integer;
  v_total_qty integer := 0;
  v_rule public.pricing_rules;
  v_unit_base integer;
  v_unit_print numeric;
  v_articles integer := 0;
  v_setup jsonb := '[]';
  v_setup_total integer := 0;
  v_discount_pct numeric := 0;
  v_discount integer := 0;
  v_minimum integer := 0;
  v_subtotal integer;
  v_total integer;
  v_area_zone numeric;
  v_area_design numeric;
begin
  select * into v_set from public.pricing_rule_sets where id = p_set;

  -- Zones imprimées : au moins un élément visible.
  for v_zone in select z from jsonb_array_elements(coalesce(p_document -> 'zones', '[]')) z loop
    select coalesce(array_agg(distinct e ->> 'type' order by e ->> 'type'), '{}') into v_types
    from jsonb_array_elements(coalesce(v_zone -> 'elements', '[]')) e
    where coalesce((e ->> 'visible')::boolean, true);
    continue when cardinality(v_types) = 0;
    v_code := v_zone ->> 'zone_code';
    v_area_zone := round((v_zone ->> 'width_mm')::numeric * (v_zone ->> 'height_mm')::numeric / 100, 2);
    v_area_design := private.design_area_cm2(v_zone);
    v_zones := v_zones || jsonb_build_object(
      'zone_id', v_zone ->> 'zone_id', 'zone_code', v_code, 'technique_code', p_techniques ->> v_code,
      'element_types', to_jsonb(v_types), 'area_zone_cm2', v_area_zone, 'area_design_cm2', v_area_design);
  end loop;

  -- Articles : prix de base + impression, par variante (les règles peuvent viser une variante).
  for v_line in select l from jsonb_array_elements(p_lines) l loop
    v_variant := (v_line ->> 'variant_id')::uuid;
    v_qty := (v_line ->> 'quantity')::integer;
    v_total_qty := v_total_qty + v_qty;
    v_rule := private.pricing_pick(p_set, 'base_price', p_product, v_variant, null, null, null);
    if v_rule.id is null then
      raise exception 'Aucun prix de base ne s''applique à cet article.' using errcode = '22023';
    end if;
    v_unit_base := v_rule.amount_fcfa;
    v_unit_print := 0;
    for v_zone in select z from jsonb_array_elements(v_zones) z loop
      v_code := v_zone ->> 'zone_code';
      v_tech := v_zone ->> 'technique_code';
      v_rule := private.pricing_pick(p_set, 'surface', p_product, v_variant, v_tech, v_code, null);
      if v_rule.id is not null then
        v_unit_print := v_unit_print + v_rule.rate_fcfa_per_cm2 * case v_rule.measure
          when 'design' then (v_zone ->> 'area_design_cm2')::numeric else (v_zone ->> 'area_zone_cm2')::numeric end;
      end if;
      v_rule := private.pricing_pick(p_set, 'zone_fee', p_product, v_variant, v_tech, v_code, null);
      v_unit_print := v_unit_print + coalesce(v_rule.amount_fcfa, 0);
      for v_type in select jsonb_array_elements_text(v_zone -> 'element_types') loop
        v_rule := private.pricing_pick(p_set, 'content_fee', p_product, v_variant, v_tech, v_code, v_type);
        v_unit_print := v_unit_print + coalesce(v_rule.amount_fcfa, 0);
      end loop;
    end loop;
    v_variants := v_variants || jsonb_build_object(
      'variant_id', v_variant, 'quantity', v_qty, 'unit_base_fcfa', v_unit_base,
      'unit_print_fcfa', round(v_unit_print)::integer,
      'amount_fcfa', (v_unit_base + round(v_unit_print)::integer) * v_qty);
    v_articles := v_articles + (v_unit_base + round(v_unit_print)::integer) * v_qty;
  end loop;

  -- Préparation : une fois par technique utilisée.
  for v_tech in select distinct z ->> 'technique_code' from jsonb_array_elements(v_zones) z order by 1 loop
    v_rule := private.pricing_pick(p_set, 'technique_setup', p_product, null, v_tech, null, null);
    if v_rule.id is not null and v_rule.amount_fcfa > 0 then
      v_setup := v_setup || jsonb_build_object('technique_code', v_tech, 'amount_fcfa', v_rule.amount_fcfa);
      v_setup_total := v_setup_total + v_rule.amount_fcfa;
    end if;
  end loop;

  -- Palier de quantité le plus élevé atteint (article précis d'abord).
  select r.discount_percent into v_discount_pct from public.pricing_rules r
  where r.rule_set_id = p_set and r.kind = 'quantity_tier' and r.min_quantity <= v_total_qty
    and (r.product_id is null or r.product_id = p_product) and r.variant_id is null
  order by r.min_quantity desc, (r.product_id is not null) desc, r.position, r.id
  limit 1;
  v_discount := round(v_articles * coalesce(v_discount_pct, 0) / 100)::integer;

  v_subtotal := v_articles + v_setup_total;
  v_total := v_subtotal - v_discount;
  v_rule := private.pricing_pick(p_set, 'minimum_charge', p_product, null, null, null, null);
  if v_rule.id is not null and v_total < v_rule.amount_fcfa then
    v_minimum := v_rule.amount_fcfa - v_total;
    v_total := v_rule.amount_fcfa;
  end if;

  return jsonb_build_object(
    'rule_set', jsonb_build_object('id', v_set.id, 'version_no', v_set.version_no, 'name', v_set.name,
                                   'is_sample', v_set.is_sample),
    'product_id', p_product,
    'quantity', v_total_qty,
    'variants', v_variants,
    'zones', v_zones,
    'setup', v_setup,
    'articles_fcfa', v_articles,
    'setup_fcfa', v_setup_total,
    'discount_percent', coalesce(v_discount_pct, 0),
    'discount_fcfa', v_discount,
    'minimum_adjustment_fcfa', v_minimum,
    'total_fcfa', v_total,
    'unit_fcfa', round(v_total::numeric / greatest(v_total_qty, 1))::integer
  );
end;
$$;

-- -----------------------------------------------------------------------------
-- Devis enregistrés : figés (aucune modification), lisibles par leur auteur et l'équipe commandes.
-- -----------------------------------------------------------------------------
create table public.price_quotes (
  id                  uuid primary key default gen_random_uuid(),
  owner_id            uuid not null default auth.uid() references auth.users (id) on delete cascade,
  rule_set_id         uuid not null references public.pricing_rule_sets (id) on delete restrict,
  product_id          uuid not null references public.products (id) on delete cascade,
  creation_version_id uuid references public.creation_versions (id) on delete set null,
  template_version_id uuid references public.template_versions (id) on delete set null,
  input               jsonb not null,
  result              jsonb not null,
  total_fcfa          integer not null check (total_fcfa >= 0),
  created_at          timestamptz not null default now(),
  expires_at          timestamptz not null,
  check (expires_at > created_at)
);
comment on table public.price_quotes is
  'Devis figés (lot 6.2) : entrée résolue + résultat + grille. Recalculé avec la même grille = même prix.';
create index price_quotes_owner_idx on public.price_quotes (owner_id, created_at desc);

alter table public.price_quotes enable row level security;
create policy "devis: lecture propre ou équipe commandes" on public.price_quotes for select to authenticated
  using (owner_id = (select auth.uid()) or (select private.has_permission('orders.read')));
revoke all on public.price_quotes from anon, authenticated;
grant select on public.price_quotes to authenticated;

-- -----------------------------------------------------------------------------
-- RPC compute_quote : prix calculé par le serveur avec la grille active.
-- Création : p_creation_id (aperçu, dernier état synchronisé, non enregistrable) ou
-- p_creation_version_id (version figée) ; modèle : p_template_version_id ; rien : article vierge.
-- -----------------------------------------------------------------------------
create or replace function public.compute_quote(
  p_product_id uuid,
  p_lines jsonb,
  p_creation_id uuid default null,
  p_creation_version_id uuid default null,
  p_template_version_id uuid default null,
  p_techniques jsonb default '{}',
  p_save boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_set uuid;
  v_doc jsonb;
  v_doc_product uuid;
  v_line jsonb;
  v_lines jsonb := '[]';
  v_seen uuid[] := '{}';
  v_variant uuid;
  v_qty integer;
  v_total_qty integer := 0;
  v_min_qty integer;
  v_zone jsonb;
  v_code text;
  v_zone_id uuid;
  v_zone_name text;
  v_tech text;
  v_techniques jsonb := '{}';
  v_result jsonb;
  v_hours integer;
  v_quote_id uuid;
  v_expires timestamptz;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  if num_nonnulls(p_creation_id, p_creation_version_id, p_template_version_id) > 1 then
    raise exception 'Un devis porte sur une seule création ou un seul modèle.' using errcode = '22023';
  end if;
  if coalesce(p_save, false) and p_creation_id is not null then
    raise exception 'Enregistrez une version de la création avant de demander un devis.' using errcode = '22023';
  end if;
  select id into v_set from public.pricing_rule_sets where status = 'active';
  if v_set is null then
    raise exception 'Les prix ne sont pas encore disponibles : aucune grille tarifaire n''est publiée.'
      using errcode = '55000';
  end if;
  if not private.product_is_public(p_product_id) then
    raise exception 'Produit indisponible.' using errcode = '22023';
  end if;

  -- Quantités par variante (répartition par tailles, M3).
  if jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) not between 1 and 50 then
    raise exception 'Indiquez entre 1 et 50 variantes.' using errcode = '22023';
  end if;
  for v_line in select l from jsonb_array_elements(p_lines) l loop
    begin
      v_variant := (v_line ->> 'variant_id')::uuid;
      v_qty := (v_line ->> 'quantity')::integer;
    exception when others then
      raise exception 'Variante ou quantité invalide.' using errcode = '22023';
    end;
    if v_variant is null or v_qty is null or v_qty not between 1 and 100000 then
      raise exception 'Quantité invalide (1 à 100 000 par variante).' using errcode = '22023';
    end if;
    if v_variant = any (v_seen) then
      raise exception 'Une variante apparaît deux fois.' using errcode = '22023';
    end if;
    if not exists (select 1 from public.product_variants
                   where id = v_variant and product_id = p_product_id and archived_at is null
                     and availability = 'available') then
      raise exception 'Variante indisponible pour cet article.' using errcode = '22023';
    end if;
    v_seen := v_seen || v_variant;
    v_total_qty := v_total_qty + v_qty;
    v_lines := v_lines || jsonb_build_object('variant_id', v_variant, 'quantity', v_qty);
  end loop;
  select coalesce((value #>> '{}')::integer, 1) into v_min_qty from public.app_settings where key = 'orders.min_quantity';
  if v_total_qty < coalesce(v_min_qty, 1) then
    raise exception 'Quantité minimale : % article(s).', v_min_qty using errcode = '22023';
  end if;

  -- Document : création de l'utilisateur (dernier état ou version figée) ou modèle publié.
  if p_creation_id is not null then
    select document, product_id into v_doc, v_doc_product from public.creations
    where id = p_creation_id and owner_id = v_uid;
    if not found then
      raise exception 'Création introuvable.' using errcode = 'P0002';
    end if;
  elsif p_creation_version_id is not null then
    select v.document, c.product_id into v_doc, v_doc_product
    from public.creation_versions v join public.creations c on c.id = v.creation_id
    where v.id = p_creation_version_id and c.owner_id = v_uid;
    if not found then
      raise exception 'Création introuvable.' using errcode = 'P0002';
    end if;
  elsif p_template_version_id is not null then
    select v.document, t.product_id into v_doc, v_doc_product
    from public.template_versions v join public.templates t on t.id = v.template_id
    where v.id = p_template_version_id
      and (private.template_is_public(t.id) or private.has_permission('templates.manage'));
    if not found then
      raise exception 'Modèle introuvable.' using errcode = 'P0002';
    end if;
  end if;
  if v_doc is not null and v_doc_product <> p_product_id then
    raise exception 'La création ne correspond pas à cet article.' using errcode = '22023';
  end if;

  -- Technique de chaque zone imprimée : choisie (M1) si la zone l'accepte, sinon la première.
  for v_zone in select z from jsonb_array_elements(coalesce(v_doc -> 'zones', '[]')) z loop
    continue when not exists (select 1 from jsonb_array_elements(coalesce(v_zone -> 'elements', '[]')) e
                              where coalesce((e ->> 'visible')::boolean, true));
    v_code := v_zone ->> 'zone_code';
    v_zone_id := (v_zone ->> 'zone_id')::uuid;
    select name into v_zone_name from public.personalization_zones where id = v_zone_id;
    if not found then
      raise exception 'La zone « % » n''existe plus : ouvrez la création pour la mettre à jour.', v_code
        using errcode = '22023';
    end if;
    v_tech := p_techniques ->> v_code;
    if v_tech is not null then
      if not exists (select 1 from public.zone_techniques zt join public.techniques t on t.code = zt.technique_code
                     where zt.zone_id = v_zone_id and zt.technique_code = v_tech and t.active) then
        raise exception 'Technique indisponible pour la zone « % ».', v_zone_name using errcode = '22023';
      end if;
    else
      select zt.technique_code into v_tech
      from public.zone_techniques zt join public.techniques t on t.code = zt.technique_code
      where zt.zone_id = v_zone_id and t.active
      order by t.position, t.code
      limit 1;
      if v_tech is null then
        raise exception 'Aucune technique d''impression n''est prévue pour la zone « % ».', v_zone_name
          using errcode = '22023';
      end if;
    end if;
    v_techniques := v_techniques || jsonb_build_object(v_code, v_tech);
  end loop;

  v_result := private.quote_compute(v_set, p_product_id, v_lines, v_doc, v_techniques);

  if coalesce(p_save, false) then
    select coalesce((value #>> '{}')::integer, 48) into v_hours
    from public.app_settings where key = 'pricing.quote_validity_hours';
    v_expires := now() + make_interval(hours => greatest(coalesce(v_hours, 48), 1));
    insert into public.price_quotes (owner_id, rule_set_id, product_id, creation_version_id, template_version_id,
                                     input, result, total_fcfa, expires_at)
    values (v_uid, v_set, p_product_id, p_creation_version_id, p_template_version_id,
            jsonb_build_object('lines', v_lines, 'techniques', v_techniques, 'document', v_doc),
            v_result, (v_result ->> 'total_fcfa')::integer, v_expires)
    returning id into v_quote_id;
    v_result := v_result || jsonb_build_object('quote_id', v_quote_id, 'expires_at', v_expires);
  end if;
  return v_result;
end;
$$;
revoke all on function public.compute_quote(uuid, jsonb, uuid, uuid, uuid, jsonb, boolean) from public, anon;
grant execute on function public.compute_quote(uuid, jsonb, uuid, uuid, uuid, jsonb, boolean) to authenticated;

revoke all on function private.pricing_pick(uuid, public.pricing_rule_kind, uuid, uuid, text, text, text) from public;
revoke all on function private.design_area_cm2(jsonb) from public;
revoke all on function private.quote_compute(uuid, uuid, jsonb, jsonb, jsonb) from public;
