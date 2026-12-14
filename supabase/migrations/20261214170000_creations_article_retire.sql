-- =============================================================================
-- Décision du 14/12/2026 : un produit qui a des créations de clients reste supprimable
-- par l'admin (selon la règle du jalon 3 : seuls les brouillons se suppriment).
-- Les créations et leurs versions sont conservées (aucune perte pour le client, et les
-- futures commandes gardent leurs versions) : produit et variante passent à null,
-- la création devient « Article retiré », consultable et supprimable, plus modifiable.
-- =============================================================================

alter table public.creations
  drop constraint if exists creations_product_id_fkey,
  drop constraint if exists creations_product_id_variant_id_fkey,
  alter column product_id drop not null,
  alter column variant_id drop not null;

alter table public.creations
  add constraint creations_product_id_fkey
    foreign key (product_id) references public.products (id) on delete set null,
  add constraint creations_product_id_variant_id_fkey
    foreign key (product_id, variant_id) references public.product_variants (product_id, id)
    on delete set null (variant_id);

-- Une variante supprimée seule laisse aussi la création « retirée » (variant_id null).
create or replace function private.creation_withdrawn(c public.creations)
returns boolean
language sql
immutable
set search_path = ''
as $$ select c.product_id is null or c.variant_id is null $$;

-- save_creation : refus explicite sur une création dont l'article a été retiré.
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
  v_exists boolean;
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
