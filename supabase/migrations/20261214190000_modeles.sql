-- =============================================================================
-- Jalon 4 · Lot 4.6 — Modèles prédéfinis versionnés et « Nos collections »
-- (Lot 07 §5 ; décision D12 du 14/12/2026 ; maquette planche 06 : Accueil « Nos collections »)
--
-- - Une collection regroupe des modèles (« Africa Style », « Street Mood »…).
-- - Un modèle est lié à un produit. L'équipe le conçoit dans l'atelier (brouillon), puis le
--   publie : chaque publication crée une version numérotée, immuable. Publier une nouvelle
--   version ne change aucune création déjà faite (elle garde son document).
-- - Chaque élément déclare s'il est modifiable par le client (`editable`) ; un élément figé
--   doit rester identique dans toute création issue du modèle (vérifié par save_creation).
-- - D12 : `customizable` = boutons « Commander » + « Personnaliser » ; sinon « Commander » seul.
-- - Lot 4.6 : textes et formes. Les images dans les modèles demandent un espace de fichiers
--   lisible par les clients (bucket `template-assets`) : lot suivant.
-- =============================================================================

create table public.template_collections (
  id          uuid primary key default gen_random_uuid(),
  name        text not null unique check (char_length(btrim(name)) between 1 and 60),
  description text check (description is null or char_length(description) <= 300),
  position    integer not null default 0,
  status      public.publication_status not null default 'draft',
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
comment on table public.template_collections is 'Collections de modèles (« Nos collections »).';

create table public.templates (
  id                 uuid primary key default gen_random_uuid(),
  collection_id      uuid references public.template_collections (id) on delete set null,
  product_id         uuid not null references public.products (id) on delete cascade,
  code               text not null unique check (code ~ '^[a-z0-9][a-z0-9-]{1,59}$'),
  name               text not null check (char_length(btrim(name)) between 1 and 80),
  description        text check (description is null or char_length(description) <= 500),
  -- D12 : personnalisable (« Commander » + « Personnaliser ») ou non (« Commander » seul).
  customizable       boolean not null default true,
  status             public.publication_status not null default 'draft',
  -- Travail en cours de l'équipe (document de création, ADR-003) ; null tant que vide.
  draft_document     jsonb,
  current_version_id uuid,
  position           integer not null default 0,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);
comment on table public.templates is 'Modèles prédéfinis (Lot 07 §5).';
create index templates_collection_idx on public.templates (collection_id, position);
create index templates_product_idx on public.templates (product_id);

create table public.template_versions (
  id             uuid primary key default gen_random_uuid(),
  template_id    uuid not null references public.templates (id) on delete cascade,
  version_no     integer not null check (version_no >= 1),
  document       jsonb not null,
  schema_version integer not null check (schema_version >= 1),
  published_at   timestamptz not null default now(),
  published_by   uuid default auth.uid() references auth.users (id) on delete set null,
  unique (template_id, version_no)
);
comment on table public.template_versions is 'Versions publiées des modèles : immuables.';

alter table public.templates
  add constraint templates_current_version_fk
  foreign key (current_version_id) references public.template_versions (id) on delete set null;

-- Une création garde la version de modèle dont elle est issue (null : création libre).
alter table public.creations
  add column template_version_id uuid references public.template_versions (id) on delete set null;

create or replace function private.template_version_immutable()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'Une version publiée ne se modifie pas.' using errcode = '42501';
end;
$$;
create trigger template_versions_immutable before update on public.template_versions
  for each row execute function private.template_version_immutable();

create trigger template_collections_updated_at before update on public.template_collections
  for each row execute function private.set_updated_at();
create trigger templates_updated_at before update on public.templates
  for each row execute function private.set_updated_at();

create trigger audit_template_collections after insert or update or delete on public.template_collections
  for each row execute function private.audit_row();
create trigger audit_templates after insert or update or delete on public.templates
  for each row execute function private.audit_row();
create trigger audit_template_versions after insert or update or delete on public.template_versions
  for each row execute function private.audit_row();

-- -----------------------------------------------------------------------------
-- Visibilité publique : modèle publié, avec une version, produit publié, collection
-- publiée (ou aucune).
-- -----------------------------------------------------------------------------
create or replace function private.template_is_public(p_template_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.templates t
    left join public.template_collections c on c.id = t.collection_id
    where t.id = p_template_id
      and t.status = 'published'
      and t.current_version_id is not null
      and private.product_is_public(t.product_id)
      and (t.collection_id is null or c.status = 'published')
  )
$$;

alter table public.template_collections enable row level security;
alter table public.templates enable row level security;
alter table public.template_versions enable row level security;

create policy "template_collections: lecture publique des publiées" on public.template_collections
  for select to anon, authenticated using (status = 'published');
create policy "template_collections: lecture complète templates.manage" on public.template_collections
  for select to authenticated using ((select private.has_permission('templates.manage')));
create policy "template_collections: création templates.manage" on public.template_collections
  for insert to authenticated with check ((select private.has_permission('templates.manage')));
create policy "template_collections: modification templates.manage" on public.template_collections
  for update to authenticated
  using ((select private.has_permission('templates.manage')))
  with check ((select private.has_permission('templates.manage')));
create policy "template_collections: suppression templates.manage" on public.template_collections
  for delete to authenticated using ((select private.has_permission('templates.manage')));

create policy "templates: lecture publique des publiés" on public.templates
  for select to anon, authenticated using ((select private.template_is_public(id)));
create policy "templates: lecture complète templates.manage" on public.templates
  for select to authenticated using ((select private.has_permission('templates.manage')));
create policy "templates: création templates.manage" on public.templates
  for insert to authenticated
  with check ((select private.has_permission('templates.manage')) and status = 'draft' and current_version_id is null);
-- Brouillon, nom, collection, réglage D12, archivage : templates.manage. La publication
-- (version et statut « publié ») passe par publish_template (templates.publish).
create policy "templates: modification templates.manage" on public.templates
  for update to authenticated
  using ((select private.has_permission('templates.manage')))
  with check ((select private.has_permission('templates.manage')));
create policy "templates: suppression des jamais publiés templates.manage" on public.templates
  for delete to authenticated
  using ((select private.has_permission('templates.manage')) and current_version_id is null);

create policy "template_versions: lecture publique" on public.template_versions
  for select to anon, authenticated using ((select private.template_is_public(template_id)));
create policy "template_versions: lecture templates.manage" on public.template_versions
  for select to authenticated using ((select private.has_permission('templates.manage')));

revoke all on public.template_collections, public.templates, public.template_versions from anon, authenticated;
grant select on public.template_collections, public.templates, public.template_versions to anon, authenticated;
grant insert, update, delete on public.template_collections to authenticated;
grant insert, delete on public.templates to authenticated;
grant update (collection_id, name, description, customizable, draft_document, position, status) on public.templates
  to authenticated;

-- Le statut « publié » ne se pose que par publish_template (une version doit exister).
create or replace function private.template_status_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status = 'published' and new.current_version_id is null then
    raise exception 'Publiez d''abord une version du modèle.' using errcode = '22023';
  end if;
  if new.status = 'published' and old.status <> 'published'
     and coalesce(current_setting('burkibuy.publishing_template', true), '') <> new.id::text
     and not (select private.has_permission('templates.publish')) then
    raise exception 'Permission « Publier une version de modèle » requise.' using errcode = '42501';
  end if;
  return new;
end;
$$;
create trigger templates_status_guard before update on public.templates
  for each row execute function private.template_status_guard();

-- -----------------------------------------------------------------------------
-- publish_template : version immuable à partir du brouillon (templates.publish)
-- -----------------------------------------------------------------------------
create or replace function public.publish_template(p_template_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_t public.templates;
  v_doc jsonb;
  v_schema integer;
  v_no integer;
  v_version_id uuid;
begin
  if not private.has_permission('templates.publish') then
    raise exception 'Permission « Publier une version de modèle » requise.' using errcode = '42501';
  end if;
  select * into v_t from public.templates where id = p_template_id for update;
  if not found then
    raise exception 'Modèle introuvable.' using errcode = 'P0002';
  end if;
  v_doc := v_t.draft_document;
  if v_doc is null or jsonb_typeof(v_doc) <> 'object' then
    raise exception 'Le modèle est vide : concevez-le dans l''atelier avant de le publier.' using errcode = '22023';
  end if;
  v_schema := (v_doc ->> 'schema_version')::integer;
  if v_schema is distinct from 1 then
    raise exception 'Version de document non prise en charge.' using errcode = '22023';
  end if;
  if (v_doc ->> 'product_id') is distinct from v_t.product_id::text then
    raise exception 'Le document ne correspond pas au produit du modèle.' using errcode = '22023';
  end if;
  if exists (
    select 1 from jsonb_array_elements(coalesce(v_doc -> 'zones', '[]'::jsonb)) z
    where not exists (
      select 1 from public.personalization_zones pz
      where pz.id = (z ->> 'zone_id')::uuid and pz.product_id = v_t.product_id and pz.status = 'active'
    )
  ) then
    raise exception 'Le modèle utilise une zone inactive ou inconnue pour ce produit.' using errcode = '22023';
  end if;
  if not exists (
    select 1 from jsonb_array_elements(coalesce(v_doc -> 'zones', '[]'::jsonb)) z,
                  jsonb_array_elements(coalesce(z -> 'elements', '[]'::jsonb)) e
  ) then
    raise exception 'Le modèle ne contient aucun élément.' using errcode = '22023';
  end if;
  if exists (
    select 1 from jsonb_array_elements(v_doc -> 'zones') z,
                  jsonb_array_elements(coalesce(z -> 'elements', '[]'::jsonb)) e
    where e ->> 'type' = 'image'
  ) then
    raise exception 'Les images dans les modèles arrivent au prochain lot : retirez-les avant de publier.'
      using errcode = '22023';
  end if;

  select coalesce(max(version_no), 0) + 1 into v_no from public.template_versions where template_id = p_template_id;
  insert into public.template_versions (template_id, version_no, document, schema_version)
  values (p_template_id, v_no, v_doc, v_schema)
  returning id into v_version_id;

  perform set_config('burkibuy.publishing_template', p_template_id::text, true);
  update public.templates set current_version_id = v_version_id, status = 'published' where id = p_template_id;
  perform set_config('burkibuy.publishing_template', '', true);

  return jsonb_build_object('version_id', v_version_id, 'version_no', v_no);
end;
$$;
revoke all on function public.publish_template(uuid) from public, anon;
grant execute on function public.publish_template(uuid) to authenticated;

-- -----------------------------------------------------------------------------
-- save_creation : + modèle d'origine (p_template_version_id) et éléments figés intacts
-- -----------------------------------------------------------------------------
drop function public.save_creation(uuid, uuid, uuid, text, jsonb, integer, boolean);

create or replace function public.save_creation(
  p_id uuid,
  p_product_id uuid,
  p_variant_id uuid,
  p_title text,
  p_document jsonb,
  p_base_revision integer,
  p_new_version boolean default false,
  p_template_version_id uuid default null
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
  v_exists boolean;
  v_template_version_id uuid;
  v_template_doc jsonb;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;

  select * into v_row from public.creations where id = p_id for update;
  v_exists := found;
  if v_exists and v_row.owner_id <> v_uid then
    raise exception 'Création introuvable.' using errcode = 'P0002';
  end if;
  if v_exists and private.creation_withdrawn(v_row) then
    raise exception 'Cet article a été retiré du catalogue : la création ne peut plus être modifiée.'
      using errcode = '22023';
  end if;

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

  -- Modèle d'origine : fixé à la création, jamais changé ensuite.
  if v_exists then
    v_template_version_id := v_row.template_version_id;
  elsif p_template_version_id is not null then
    select tv.document into v_template_doc
    from public.template_versions tv
    join public.templates t on t.id = tv.template_id
    where tv.id = p_template_version_id
      and t.product_id = p_product_id
      and t.customizable
      and private.template_is_public(t.id);
    if not found then
      raise exception 'Modèle indisponible ou non personnalisable.' using errcode = '22023';
    end if;
    v_template_version_id := p_template_version_id;
  end if;
  if v_template_version_id is not null then
    if v_template_doc is null then
      select document into v_template_doc from public.template_versions where id = v_template_version_id;
    end if;
    -- Chaque élément figé du modèle doit se retrouver tel quel dans sa zone.
    if exists (
      select 1
      from jsonb_array_elements(coalesce(v_template_doc -> 'zones', '[]'::jsonb)) tz,
           jsonb_array_elements(coalesce(tz -> 'elements', '[]'::jsonb)) te
      where (te ->> 'editable')::boolean is false
        and not exists (
          select 1 from jsonb_array_elements(p_document -> 'zones') cz
          where cz ->> 'zone_id' = tz ->> 'zone_id'
            and coalesce(cz -> 'elements', '[]'::jsonb) @> jsonb_build_array(te)
        )
    ) then
      raise exception 'Les éléments figés du modèle ne peuvent pas être modifiés.' using errcode = '22023';
    end if;
  end if;

  if v_exists then
    if v_row.product_id <> p_product_id or v_row.variant_id <> p_variant_id then
      raise exception 'Le produit d''une création ne change pas.' using errcode = '22023';
    end if;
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
    insert into public.creations (id, owner_id, product_id, variant_id, title, document, schema_version,
                                  template_version_id)
    values (p_id, v_uid, p_product_id, p_variant_id, v_title, p_document, v_schema, v_template_version_id)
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
revoke all on function public.save_creation(uuid, uuid, uuid, text, jsonb, integer, boolean, uuid) from public, anon;
grant execute on function public.save_creation(uuid, uuid, uuid, text, jsonb, integer, boolean, uuid) to authenticated;
