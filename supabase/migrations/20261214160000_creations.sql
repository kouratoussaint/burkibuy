-- =============================================================================
-- Jalon 4 · Lot 4.5 — Créations : brouillons synchronisés et versions immuables
-- (Lot 07 §11 ; rapport de phase 1 §6.5 « Sauvegarder un brouillon »)
--
-- - Le brouillon (`creations.document`) est enregistré d'abord sur le téléphone, puis
--   envoyé avec un numéro de révision. Si le serveur porte une révision plus récente
--   (autre appareil), rien n'est écrasé : le serveur renvoie sa version et le client choisit.
-- - « Enregistrer » crée en plus une version numérotée (`creation_versions`), immuable :
--   les devis et commandes (jalons 5 et 6) ne référenceront que des versions.
-- - Les brouillons ne sont pas journalisés (une écriture par sauvegarde automatique) ;
--   les versions sont inaltérables par construction.
-- =============================================================================

create table public.creations (
  id                 uuid primary key,
  owner_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  product_id         uuid not null references public.products (id) on delete restrict,
  variant_id         uuid not null,
  title              text not null check (char_length(title) between 1 and 80),
  document           jsonb not null,
  schema_version     integer not null check (schema_version >= 1),
  revision           integer not null default 1 check (revision >= 1),
  current_version_id uuid,
  status             text not null default 'draft' check (status in ('draft')),
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  foreign key (product_id, variant_id) references public.product_variants (product_id, id) on delete restrict
);
comment on table public.creations is
  'Créations des clients : brouillon synchronisé (révision) et dernière version enregistrée.';
create index creations_owner_idx on public.creations (owner_id, updated_at desc);

create table public.creation_versions (
  id             uuid primary key default gen_random_uuid(),
  creation_id    uuid not null references public.creations (id) on delete cascade,
  version_no     integer not null check (version_no >= 1),
  document       jsonb not null,
  schema_version integer not null check (schema_version >= 1),
  created_at     timestamptz not null default now(),
  unique (creation_id, version_no)
);
comment on table public.creation_versions is
  'Versions enregistrées d''une création : immuables (Lot 07 §11).';

alter table public.creations
  add constraint creations_current_version_fk
  foreign key (current_version_id) references public.creation_versions (id) on delete set null;

create or replace function private.creation_version_immutable()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'Une version enregistrée ne se modifie pas.' using errcode = '42501';
end;
$$;
create trigger creation_versions_immutable before update on public.creation_versions
  for each row execute function private.creation_version_immutable();

-- RLS : le propriétaire lit et supprime ses créations ; l'écriture passe par save_creation.
-- (L'équipe lira les versions commandées au jalon 5, par une règle dédiée.)
alter table public.creations enable row level security;
alter table public.creation_versions enable row level security;

create policy "creations: lecture propre" on public.creations
  for select to authenticated using (owner_id = (select auth.uid()));
create policy "creations: suppression propre" on public.creations
  for delete to authenticated using (owner_id = (select auth.uid()));
create policy "creation_versions: lecture propre" on public.creation_versions
  for select to authenticated
  using (exists (
    select 1 from public.creations c where c.id = creation_id and c.owner_id = (select auth.uid())
  ));

revoke all on public.creations, public.creation_versions from anon, authenticated;
grant select, delete on public.creations to authenticated;
grant select on public.creation_versions to authenticated;

-- -----------------------------------------------------------------------------
-- save_creation : sauvegarde du brouillon (et version si p_new_version)
-- Réponse : {"status": "saved", "revision": n, "version_no": v|null}
--        ou {"status": "conflict", "revision": n, "title": …, "document": …, "updated_at": …}
-- -----------------------------------------------------------------------------
create or replace function public.save_creation(
  p_id uuid,
  p_product_id uuid,
  p_variant_id uuid,
  p_title text,
  p_document jsonb,
  p_base_revision integer,
  p_new_version boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_row public.creations;
  v_title text := btrim(coalesce(p_title, ''));
  v_schema integer;
  v_zone_ids uuid[];
  v_asset_ids uuid[];
  v_version_no integer;
  v_version_id uuid;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;

  -- Contrôles du document (le contrat JSON complet est vérifié par l'application et,
  -- au lot 4.7, par le rendu de production).
  if p_document is null or jsonb_typeof(p_document) <> 'object' then
    raise exception 'Document de création invalide.' using errcode = '22023';
  end if;
  if octet_length(p_document::text) > 1048576 then
    raise exception 'Création trop volumineuse.' using errcode = '22023';
  end if;
  v_schema := (p_document ->> 'schema_version')::integer;
  if v_schema is distinct from 1 then
    raise exception 'Version de document non prise en charge.' using errcode = '22023';
  end if;
  if (p_document ->> 'product_id') is distinct from p_product_id::text
     or (p_document ->> 'variant_id') is distinct from p_variant_id::text then
    raise exception 'Le document ne correspond pas au produit.' using errcode = '22023';
  end if;
  if char_length(v_title) not between 1 and 80 then
    raise exception 'Le titre doit faire entre 1 et 80 caractères.' using errcode = '22023';
  end if;

  -- Zones : toutes celles du produit (l'instantané garde leurs dimensions d'origine).
  select array_agg((z ->> 'zone_id')::uuid) into v_zone_ids
  from jsonb_array_elements(coalesce(p_document -> 'zones', '[]'::jsonb)) z;
  if coalesce(array_length(v_zone_ids, 1), 0) = 0 then
    raise exception 'La création doit contenir au moins une zone.' using errcode = '22023';
  end if;
  if exists (
    select 1 from unnest(v_zone_ids) zid
    where not exists (
      select 1 from public.personalization_zones pz where pz.id = zid and pz.product_id = p_product_id
    )
  ) then
    raise exception 'Zone inconnue pour ce produit.' using errcode = '22023';
  end if;

  -- Images : 10 au plus (M14), uniquement des imports du client.
  select coalesce(array_agg((e ->> 'asset_id')::uuid), '{}') into v_asset_ids
  from jsonb_array_elements(p_document -> 'zones') z,
       jsonb_array_elements(coalesce(z -> 'elements', '[]'::jsonb)) e
  where e ->> 'type' = 'image';
  if coalesce(array_length(v_asset_ids, 1), 0) > 10 then
    raise exception '10 images au maximum par création.' using errcode = '22023';
  end if;
  if exists (
    select 1 from unnest(v_asset_ids) aid
    where not exists (select 1 from public.assets a where a.id = aid and a.owner_id = v_uid)
  ) then
    raise exception 'Image introuvable parmi vos imports.' using errcode = '22023';
  end if;

  select * into v_row from public.creations where id = p_id for update;

  if found then
    if v_row.owner_id <> v_uid then
      raise exception 'Création introuvable.' using errcode = 'P0002';
    end if;
    if v_row.product_id <> p_product_id or v_row.variant_id <> p_variant_id then
      raise exception 'Le produit d''une création ne change pas.' using errcode = '22023';
    end if;
    -- Révision plus récente ailleurs : rien n'est écrasé, le client choisit.
    if v_row.revision <> p_base_revision then
      return jsonb_build_object(
        'status', 'conflict',
        'revision', v_row.revision,
        'title', v_row.title,
        'document', v_row.document,
        'updated_at', v_row.updated_at
      );
    end if;
    update public.creations
      set title = v_title, document = p_document, schema_version = v_schema,
          revision = revision + 1, updated_at = now()
      where id = p_id
      returning * into v_row;
  else
    if not private.product_is_public(p_product_id) then
      raise exception 'Produit indisponible.' using errcode = '22023';
    end if;
    insert into public.creations (id, owner_id, product_id, variant_id, title, document, schema_version)
    values (p_id, v_uid, p_product_id, p_variant_id, v_title, p_document, v_schema)
    returning * into v_row;
  end if;

  if coalesce(p_new_version, false) then
    select coalesce(max(version_no), 0) + 1 into v_version_no
    from public.creation_versions where creation_id = p_id;
    insert into public.creation_versions (creation_id, version_no, document, schema_version)
    values (p_id, v_version_no, p_document, v_schema)
    returning id into v_version_id;
    update public.creations set current_version_id = v_version_id where id = p_id;
  end if;

  return jsonb_build_object('status', 'saved', 'revision', v_row.revision, 'version_no', v_version_no);
end;
$$;
revoke all on function public.save_creation(uuid, uuid, uuid, text, jsonb, integer, boolean) from public, anon;
grant execute on function public.save_creation(uuid, uuid, uuid, text, jsonb, integer, boolean) to authenticated;
