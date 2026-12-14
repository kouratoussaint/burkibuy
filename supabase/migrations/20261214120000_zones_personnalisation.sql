-- =============================================================================
-- Jalon 4 · Lot 4.2 — Zones de personnalisation (Lot 07 §3, §7 ; dossier maître §7)
-- Une zone = surface imprimable d'un produit (ou d'une variante) : dimensions physiques
-- en mm, marge de sécurité, face du support, éléments autorisés, techniques possibles.
-- Les dimensions réelles sont saisies par l'atelier (A9) : aucune valeur par défaut.
-- Toute modification de dimensions incrémente la version de la zone : un document de
-- création (qui embarque un instantané des dimensions, ADR-003) détecte le changement.
-- =============================================================================

-- Techniques confirmées par le dossier (Lot 07 §7). La compatibilité réelle dépend du
-- produit, du matériau, de la couleur et de l'équipement : elle est réglée zone par zone.
create table public.techniques (
  code       text primary key check (code ~ '^[a-z_]{2,30}$'),
  name       text not null,
  active     boolean not null default true,
  position   integer not null default 0
);
insert into public.techniques (code, name, position) values
  ('sublimation', 'Sublimation', 1),
  ('dtf', 'DTF', 2),
  ('screen_print', 'Sérigraphie', 3),
  ('flex', 'Flex', 4);

create type public.zone_status as enum ('draft', 'active', 'archived');
create type public.support_face as enum ('front', 'back', 'left', 'right', 'other');

create table public.personalization_zones (
  id                    uuid primary key default gen_random_uuid(),
  product_id            uuid not null references public.products (id) on delete cascade,
  -- Zone propre à une variante (null = toutes les variantes du produit).
  variant_id            uuid,
  code                  text not null check (code ~ '^[a-z0-9]+(-[a-z0-9]+)*$' and char_length(code) <= 40),
  name                  text not null check (char_length(name) between 1 and 60),
  face                  public.support_face not null default 'front',
  width_mm              numeric(8, 2) not null check (width_mm > 0 and width_mm <= 5000),
  height_mm             numeric(8, 2) not null check (height_mm > 0 and height_mm <= 5000),
  safe_margin_mm        numeric(8, 2) not null default 0 check (safe_margin_mm >= 0),
  allowed_element_types text[] not null default array['text', 'image', 'shape']
                        check (allowed_element_types <@ array['text', 'image', 'shape'] and cardinality(allowed_element_types) > 0),
  -- Position de la zone sur la photo de la face (aperçu 2D, lot 4.7) : {x, y, w, h} normalisés 0..1.
  preview_box           jsonb check (
                          preview_box is null or (
                            jsonb_typeof(preview_box) = 'object'
                            and (preview_box ->> 'x')::numeric between 0 and 1
                            and (preview_box ->> 'y')::numeric between 0 and 1
                            and (preview_box ->> 'w')::numeric > 0 and (preview_box ->> 'w')::numeric <= 1
                            and (preview_box ->> 'h')::numeric > 0 and (preview_box ->> 'h')::numeric <= 1
                          )
                        ),
  notes                 text check (char_length(notes) <= 500),
  position              integer not null default 0,
  version               integer not null default 1,
  status                public.zone_status not null default 'draft',
  created_by            uuid default auth.uid() references auth.users (id) on delete set null,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),
  foreign key (product_id, variant_id) references public.product_variants (product_id, id) on delete cascade,
  check (safe_margin_mm * 2 < least(width_mm, height_mm))
);
comment on table public.personalization_zones is
  'Zones imprimables. Dimensions en mm saisies par l''atelier ; version incrémentée à chaque changement de dimensions.';
create unique index personalization_zones_code_idx
  on public.personalization_zones (product_id, coalesce(variant_id, '00000000-0000-0000-0000-000000000000'::uuid), code)
  where status <> 'archived';
create index personalization_zones_product_idx on public.personalization_zones (product_id, status, position);

create table public.zone_techniques (
  zone_id        uuid not null references public.personalization_zones (id) on delete cascade,
  technique_code text not null references public.techniques (code) on update cascade,
  primary key (zone_id, technique_code)
);

-- Version : +1 quand les dimensions ou la marge changent.
create or replace function private.zone_bump_version()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if (new.width_mm, new.height_mm, new.safe_margin_mm) is distinct from (old.width_mm, old.height_mm, old.safe_margin_mm) then
    new.version := old.version + 1;
  else
    new.version := old.version;
  end if;
  return new;
end;
$$;
create trigger personalization_zones_version before update on public.personalization_zones
  for each row execute function private.zone_bump_version();
create trigger personalization_zones_updated_at before update on public.personalization_zones
  for each row execute function private.set_updated_at();
create trigger audit_personalization_zones after insert or update or delete on public.personalization_zones
  for each row execute function private.audit_row();
create trigger audit_zone_techniques after insert or delete on public.zone_techniques
  for each row execute function private.audit_row();
create trigger audit_techniques after insert or update or delete on public.techniques
  for each row execute function private.audit_row();

-- -----------------------------------------------------------------------------
-- RLS : lecture publique des zones actives d'un produit publié ; écriture zones.manage
-- -----------------------------------------------------------------------------
alter table public.techniques enable row level security;
alter table public.personalization_zones enable row level security;
alter table public.zone_techniques enable row level security;

create policy "techniques: lecture" on public.techniques for select to anon, authenticated using (true);
create policy "techniques: écriture zones.manage" on public.techniques
  for all to authenticated
  using ((select private.has_permission('zones.manage')))
  with check ((select private.has_permission('zones.manage')));

create policy "zones: lecture publique (active, produit publié)" on public.personalization_zones
  for select to anon, authenticated
  using (status = 'active' and (select private.product_is_public(product_id)));
create policy "zones: lecture complète zones.manage" on public.personalization_zones
  for select to authenticated using ((select private.has_permission('zones.manage')));
create policy "zones: création zones.manage" on public.personalization_zones
  for insert to authenticated with check ((select private.has_permission('zones.manage')));
create policy "zones: modification zones.manage" on public.personalization_zones
  for update to authenticated
  using ((select private.has_permission('zones.manage')))
  with check ((select private.has_permission('zones.manage')));
-- Une zone déjà activée s'archive (des créations y font référence) ; seuls les brouillons se suppriment.
create policy "zones: suppression des brouillons zones.manage" on public.personalization_zones
  for delete to authenticated using (status = 'draft' and (select private.has_permission('zones.manage')));

create policy "zone_techniques: lecture" on public.zone_techniques
  for select to anon, authenticated
  using (exists (select 1 from public.personalization_zones z where z.id = zone_id));
create policy "zone_techniques: écriture zones.manage" on public.zone_techniques
  for all to authenticated
  using ((select private.has_permission('zones.manage')))
  with check ((select private.has_permission('zones.manage')));

-- Remplace la liste des techniques d'une zone en une seule transaction.
create or replace function public.set_zone_techniques(p_zone_id uuid, p_codes text[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_unknown text;
begin
  if not private.has_permission('zones.manage') then
    raise exception 'Permission zones.manage requise.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.personalization_zones where id = p_zone_id) then
    raise exception 'Zone introuvable.' using errcode = 'P0002';
  end if;
  select c into v_unknown from unnest(coalesce(p_codes, '{}')) c
  where c not in (select code from public.techniques where active) limit 1;
  if v_unknown is not null then
    raise exception 'Technique inconnue ou inactive : %', v_unknown using errcode = '22023';
  end if;
  delete from public.zone_techniques where zone_id = p_zone_id and technique_code <> all (coalesce(p_codes, '{}'));
  insert into public.zone_techniques (zone_id, technique_code)
  select p_zone_id, c from unnest(coalesce(p_codes, '{}')) c
  on conflict do nothing;
end;
$$;
revoke all on function public.set_zone_techniques(uuid, text[]) from public, anon;
grant execute on function public.set_zone_techniques(uuid, text[]) to authenticated;
