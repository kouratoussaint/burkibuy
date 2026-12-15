-- =============================================================================
-- Jalon 6 · Lot 6.1 — Règles tarifaires versionnées (ADR-008, D4)
-- Une grille = une version de règles. Brouillon modifiable (pricing.manage), publication par RPC
-- (pricing.publish) : la grille active précédente est retirée, une seule active à la fois.
-- Une grille publiée ou retirée ne change plus : un devis reste reproductible avec sa version.
--
-- Les tarifs réels de l'atelier (A6) ne sont pas connus : la migration crée une grille d'ESSAI
-- en brouillon, marquée is_sample (« tarifs fictifs »), à publier sur staging pour tester.
-- Les questions métier ouvertes sont des réglages de la grille, pas des choix codés :
--   M2 surface facturée : measure = 'zone' (zone entière) ou 'design' (boîte englobante de la création) ;
--   M4 type de contenu  : règles content_fee (supplément par zone contenant du texte, une image, une forme) ;
--   M5 validité du devis : réglage pricing.quote_validity_hours ; M3 quantité minimale : orders.min_quantity.
-- =============================================================================

create type public.pricing_set_status as enum ('draft', 'active', 'retired');
create type public.pricing_rule_kind as enum (
  'base_price',       -- prix de l'article vierge, par unité (générique, produit ou variante)
  'surface',          -- impression : FCFA par cm², par unité, selon la mesure (M2)
  'zone_fee',         -- forfait par zone imprimée, par unité
  'technique_setup',  -- frais de préparation par technique, une fois par ligne
  'content_fee',      -- supplément par zone contenant un type d'élément, par unité (M4)
  'quantity_tier',    -- remise en % à partir d'une quantité
  'minimum_charge',   -- montant minimal d'une ligne
  'delivery'          -- frais de livraison (ville ou par défaut), utilisés au tunnel de commande
);

create table public.pricing_rule_sets (
  id             uuid primary key default gen_random_uuid(),
  version_no     integer not null unique check (version_no > 0),
  name           text not null check (char_length(name) between 1 and 80),
  is_sample      boolean not null default false,
  status         public.pricing_set_status not null default 'draft',
  effective_from timestamptz,
  published_by   uuid references auth.users (id) on delete set null,
  notes          text check (char_length(notes) <= 500),
  created_by     uuid default auth.uid() references auth.users (id) on delete set null,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  check ((status = 'draft') = (effective_from is null))
);
comment on table public.pricing_rule_sets is
  'Versions de règles tarifaires. Une seule active ; publiée ou retirée = figée. is_sample : tarifs fictifs.';
create unique index pricing_rule_sets_one_active on public.pricing_rule_sets ((true)) where status = 'active';

create table public.pricing_rules (
  id                uuid primary key default gen_random_uuid(),
  rule_set_id       uuid not null references public.pricing_rule_sets (id) on delete cascade,
  kind              public.pricing_rule_kind not null,
  -- Portée (null = toutes) : la règle la plus précise l'emporte.
  product_id        uuid references public.products (id) on delete cascade,
  variant_id        uuid references public.product_variants (id) on delete cascade,
  technique_code    text references public.techniques (code) on update cascade,
  zone_code         text check (zone_code ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  element_type      text check (element_type in ('text', 'image', 'shape')),
  city              text check (char_length(city) between 1 and 80),
  -- Valeurs
  amount_fcfa       integer check (amount_fcfa between 0 and 100000000),
  rate_fcfa_per_cm2 numeric(10, 2) check (rate_fcfa_per_cm2 between 0 and 100000),
  measure           text check (measure in ('zone', 'design')),
  min_quantity      integer check (min_quantity between 1 and 1000000),
  discount_percent  numeric(5, 2) check (discount_percent between 0 and 90),
  position          integer not null default 0,
  created_at        timestamptz not null default now(),
  -- Champs requis et permis selon le type de règle.
  check (case kind
    when 'base_price' then amount_fcfa is not null and technique_code is null and zone_code is null
      and element_type is null and city is null and rate_fcfa_per_cm2 is null and min_quantity is null
    when 'surface' then rate_fcfa_per_cm2 is not null and measure is not null and amount_fcfa is null
      and element_type is null and city is null and min_quantity is null
    when 'zone_fee' then amount_fcfa is not null and element_type is null and city is null
      and rate_fcfa_per_cm2 is null and min_quantity is null
    when 'technique_setup' then amount_fcfa is not null and technique_code is not null and zone_code is null
      and element_type is null and city is null and rate_fcfa_per_cm2 is null and min_quantity is null
    when 'content_fee' then amount_fcfa is not null and element_type is not null and city is null
      and rate_fcfa_per_cm2 is null and min_quantity is null
    when 'quantity_tier' then min_quantity is not null and discount_percent is not null and amount_fcfa is null
      and rate_fcfa_per_cm2 is null and element_type is null and city is null and technique_code is null and zone_code is null
    when 'minimum_charge' then amount_fcfa is not null and element_type is null and city is null
      and rate_fcfa_per_cm2 is null and min_quantity is null and technique_code is null and zone_code is null
    when 'delivery' then amount_fcfa is not null and product_id is null and variant_id is null and technique_code is null
      and zone_code is null and element_type is null and rate_fcfa_per_cm2 is null and min_quantity is null
  end),
  check (measure is null or kind = 'surface'),
  check (discount_percent is null or kind = 'quantity_tier'),
  check (variant_id is null or product_id is not null)
);
create index pricing_rules_set_idx on public.pricing_rules (rule_set_id, kind, position);

create trigger pricing_rule_sets_updated_at before update on public.pricing_rule_sets
  for each row execute function private.set_updated_at();
create trigger audit_pricing_rule_sets after insert or update or delete on public.pricing_rule_sets
  for each row execute function private.audit_row();
create trigger audit_pricing_rules after insert or update or delete on public.pricing_rules
  for each row execute function private.audit_row();

-- Une grille publiée ou retirée est figée : ni ses règles ni ses informations ne changent.
create or replace function private.pricing_rules_draft_only()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_set uuid := coalesce(new.rule_set_id, old.rule_set_id);
begin
  if tg_op = 'UPDATE' and new.rule_set_id <> old.rule_set_id then
    raise exception 'Une règle ne change pas de grille.' using errcode = '22023';
  end if;
  if (select status from public.pricing_rule_sets where id = v_set) <> 'draft' then
    raise exception 'Grille publiée : créez une nouvelle version pour modifier les tarifs.' using errcode = '22023';
  end if;
  return coalesce(new, old);
end;
$$;
create trigger pricing_rules_draft_only before insert or update or delete on public.pricing_rules
  for each row execute function private.pricing_rules_draft_only();

create or replace function private.pricing_sets_frozen()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  -- Seule la publication (RPC, réglage local pricing.publishing) change le statut.
  if (new.status, new.effective_from, new.published_by, new.version_no)
     is distinct from (old.status, old.effective_from, old.published_by, old.version_no)
     and coalesce(current_setting('pricing.publishing', true), '') <> 'on' then
    raise exception 'Le statut d''une grille change seulement par publication.' using errcode = '22023';
  end if;
  if old.status <> 'draft' and (new.name, new.notes, new.is_sample) is distinct from (old.name, old.notes, old.is_sample) then
    raise exception 'Grille publiée : elle ne se modifie plus.' using errcode = '22023';
  end if;
  return new;
end;
$$;
create trigger pricing_sets_frozen before update on public.pricing_rule_sets
  for each row execute function private.pricing_sets_frozen();

-- -----------------------------------------------------------------------------
-- RLS : lecture pricing.read ou pricing.manage ; écriture des brouillons pricing.manage
-- -----------------------------------------------------------------------------
alter table public.pricing_rule_sets enable row level security;
alter table public.pricing_rules enable row level security;

create policy "grilles: lecture" on public.pricing_rule_sets for select to authenticated
  using ((select private.has_permission('pricing.read')) or (select private.has_permission('pricing.manage')));
create policy "grilles: modification des brouillons" on public.pricing_rule_sets for update to authenticated
  using ((select private.has_permission('pricing.manage')))
  with check ((select private.has_permission('pricing.manage')));
create policy "grilles: suppression des brouillons" on public.pricing_rule_sets for delete to authenticated
  using (status = 'draft' and (select private.has_permission('pricing.manage')));

create policy "règles: lecture" on public.pricing_rules for select to authenticated
  using ((select private.has_permission('pricing.read')) or (select private.has_permission('pricing.manage')));
create policy "règles: écriture pricing.manage" on public.pricing_rules for all to authenticated
  using ((select private.has_permission('pricing.manage')))
  with check ((select private.has_permission('pricing.manage')));

revoke all on public.pricing_rule_sets, public.pricing_rules from anon, authenticated;
grant select, delete on public.pricing_rule_sets to authenticated;
grant update (name, notes, is_sample) on public.pricing_rule_sets to authenticated;
grant select, insert, update, delete on public.pricing_rules to authenticated;

-- -----------------------------------------------------------------------------
-- RPC : nouvelle version (copie d'une grille) et publication
-- -----------------------------------------------------------------------------
create or replace function public.create_pricing_draft(p_from uuid default null, p_name text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_from uuid := p_from;
  v_id uuid;
  v_version integer;
  v_sample boolean := false;
begin
  if not private.has_permission('pricing.manage') then
    raise exception 'Permission pricing.manage requise.' using errcode = '42501';
  end if;
  if v_from is null then
    select id into v_from from public.pricing_rule_sets where status = 'active';
  end if;
  if v_from is not null then
    select is_sample into v_sample from public.pricing_rule_sets where id = v_from;
    if not found then
      raise exception 'Grille introuvable.' using errcode = 'P0002';
    end if;
  end if;
  select coalesce(max(version_no), 0) + 1 into v_version from public.pricing_rule_sets;
  insert into public.pricing_rule_sets (version_no, name, is_sample)
  values (v_version, coalesce(nullif(trim(p_name), ''), 'Version ' || v_version), coalesce(v_sample, false))
  returning id into v_id;
  if v_from is not null then
    insert into public.pricing_rules (rule_set_id, kind, product_id, variant_id, technique_code, zone_code, element_type,
      city, amount_fcfa, rate_fcfa_per_cm2, measure, min_quantity, discount_percent, position)
    select v_id, kind, product_id, variant_id, technique_code, zone_code, element_type,
      city, amount_fcfa, rate_fcfa_per_cm2, measure, min_quantity, discount_percent, position
    from public.pricing_rules where rule_set_id = v_from;
  end if;
  return v_id;
end;
$$;
revoke all on function public.create_pricing_draft(uuid, text) from public, anon;
grant execute on function public.create_pricing_draft(uuid, text) to authenticated;

create or replace function public.publish_pricing_rule_set(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_status public.pricing_set_status;
begin
  if not private.has_permission('pricing.publish') then
    raise exception 'Permission pricing.publish requise.' using errcode = '42501';
  end if;
  select status into v_status from public.pricing_rule_sets where id = p_id for update;
  if not found then
    raise exception 'Grille introuvable.' using errcode = 'P0002';
  end if;
  if v_status <> 'draft' then
    raise exception 'Seul un brouillon se publie.' using errcode = '22023';
  end if;
  if not exists (select 1 from public.pricing_rules where rule_set_id = p_id and kind = 'base_price'
                 and product_id is null) then
    raise exception 'La grille doit avoir un prix de base général (pour tous les articles).' using errcode = '22023';
  end if;
  perform set_config('pricing.publishing', 'on', true);
  update public.pricing_rule_sets set status = 'retired' where status = 'active';
  update public.pricing_rule_sets
    set status = 'active', effective_from = now(), published_by = auth.uid()
    where id = p_id;
  perform set_config('pricing.publishing', 'off', true);
end;
$$;
revoke all on function public.publish_pricing_rule_set(uuid) from public, anon;
grant execute on function public.publish_pricing_rule_set(uuid) to authenticated;

-- -----------------------------------------------------------------------------
-- Réglages provisoires (M3, M5) et grille d'essai (tarifs FICTIFS, brouillon)
-- -----------------------------------------------------------------------------
insert into public.app_settings (key, value, is_public) values
  ('pricing.quote_validity_hours', '48'::jsonb, true),  -- M5 : à confirmer par l'atelier
  ('orders.min_quantity', '1'::jsonb, true)             -- M3 : à confirmer par l'atelier
on conflict (key) do nothing;

do $$
declare
  v_set uuid;
begin
  if exists (select 1 from public.pricing_rule_sets) then
    return;
  end if;
  insert into public.pricing_rule_sets (version_no, name, is_sample, notes)
  values (1, 'Grille d''essai (tarifs fictifs)', true,
          'Valeurs inventées pour tester le calcul : à remplacer par les tarifs de l''atelier (A6) avant toute vente.')
  returning id into v_set;
  insert into public.pricing_rules (rule_set_id, kind, amount_fcfa, rate_fcfa_per_cm2, measure, technique_code,
    element_type, min_quantity, discount_percent, position) values
    (v_set, 'base_price', 3000, null, null, null, null, null, null, 1),
    (v_set, 'surface', null, 1.5, 'zone', null, null, null, null, 2),
    (v_set, 'zone_fee', 500, null, null, null, null, null, null, 3),
    (v_set, 'technique_setup', 1000, null, null, 'dtf', null, null, null, 4),
    (v_set, 'technique_setup', 1500, null, null, 'sublimation', null, null, null, 5),
    (v_set, 'technique_setup', 5000, null, null, 'screen_print', null, null, null, 6),
    (v_set, 'technique_setup', 1000, null, null, 'flex', null, null, null, 7),
    (v_set, 'content_fee', 300, null, null, null, 'image', null, null, 8),
    (v_set, 'quantity_tier', null, null, null, null, null, 10, 5, 9),
    (v_set, 'quantity_tier', null, null, null, null, null, 50, 10, 10),
    (v_set, 'minimum_charge', 2000, null, null, null, null, null, null, 11),
    (v_set, 'delivery', 1000, null, null, null, null, null, null, 12);
end;
$$;
