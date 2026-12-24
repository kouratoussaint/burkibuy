-- =============================================================================
-- Jalon 5 · Lot 5.5 — Dépôt des vrais modèles 3D (fichiers GLB de l'atelier, question A10)
-- Un produit peut recevoir un fichier GLB déposé par l'admin (zones.manage) dans le bucket
-- public models-3d, dossier = identifiant du produit. model_key garde le « type » de modèle
-- (tee-shirt, mug…) : sa disposition des faces sert si le fichier n'en décrit pas (layout).
-- Sans fichier, c'est le modèle provisoire embarqué (lot 5.4) qui s'affiche.
-- Cahier des charges du fichier : docs/architecture/MODELES_3D.md.
-- =============================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('models-3d', 'models-3d', true, 10485760, array['model/gltf-binary', 'application/octet-stream'])
on conflict (id) do nothing;

-- Lecture publique (modèles d'articles, rien de personnel) ; écriture zones.manage, dans le
-- dossier d'un produit existant, fichier .glb uniquement : « <produit>/<uuid>.glb ».
create policy "models-3d: lecture" on storage.objects
  for select to anon, authenticated using (bucket_id = 'models-3d');
create policy "models-3d: dépôt zones.manage" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'models-3d'
    and (select private.has_permission('zones.manage'))
    and name ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.glb$'
    -- (objects.name qualifié : dans la sous-requête, « name » serait celui du produit)
    and exists (select 1 from public.products p where p.id::text = split_part(objects.name, '/', 1))
  );
create policy "models-3d: suppression zones.manage" on storage.objects
  for delete to authenticated
  using (bucket_id = 'models-3d' and (select private.has_permission('zones.manage')));

-- Disposition des faces décrite par le fichier (extras « burkibuy » du GLB), même forme que
-- packages/creation_schema/models_3d.json : {default_face, texture?, faces: {front: {uv, mm, center, wrap?}, …}}.
create or replace function private.valid_model_layout(p jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p is null or (
    jsonb_typeof(p) = 'object'
    and jsonb_typeof(p -> 'faces') = 'object'
    and (p ->> 'default_face') in ('front', 'back', 'left', 'right', 'other')
    and (p -> 'faces') ? (p ->> 'default_face')
    and (p -> 'texture' is null or (
      jsonb_typeof(p -> 'texture') = 'array' and jsonb_array_length(p -> 'texture') = 2
      and (p -> 'texture' ->> 0)::numeric between 64 and 4096 and (p -> 'texture' ->> 1)::numeric between 64 and 4096))
    and not exists (
      select 1 from jsonb_each(p -> 'faces') f(key, face)
      where f.key not in ('front', 'back', 'left', 'right', 'other')
        or jsonb_typeof(f.face -> 'uv') is distinct from 'array' or jsonb_array_length(f.face -> 'uv') <> 4
        or jsonb_typeof(f.face -> 'mm') is distinct from 'array' or jsonb_array_length(f.face -> 'mm') <> 2
        or jsonb_typeof(f.face -> 'center') is distinct from 'array' or jsonb_array_length(f.face -> 'center') <> 2
        or exists (select 1 from jsonb_array_elements(f.face -> 'uv') v
                   where jsonb_typeof(v) <> 'number' or v::text::numeric not between 0 and 1)
        or (f.face -> 'uv' ->> 0)::numeric >= (f.face -> 'uv' ->> 2)::numeric
        or (f.face -> 'uv' ->> 1)::numeric >= (f.face -> 'uv' ->> 3)::numeric
        or exists (select 1 from jsonb_array_elements(f.face -> 'mm') v
                   where jsonb_typeof(v) <> 'number' or v::text::numeric not between 1 and 5000)
        or exists (select 1 from jsonb_array_elements(f.face -> 'center') v
                   where jsonb_typeof(v) <> 'number' or v::text::numeric not between 0 and 1)
    )
  )
$$;

alter table public.product_3d_models
  add column storage_path text check (
    storage_path ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.glb$'
  ),
  add column file_name text check (char_length(file_name) between 1 and 120),
  add column file_size integer check (file_size between 1 and 10485760),
  add column layout jsonb check (private.valid_model_layout(layout)),
  -- Le fichier est rangé dans le dossier de son produit ; nom et taille vont avec le fichier.
  add constraint product_3d_models_file_coherent check (
    (storage_path is null and file_name is null and file_size is null and layout is null)
    or (storage_path is not null and file_name is not null and file_size is not null
        and split_part(storage_path, '/', 1) = product_id::text)
  );
comment on column public.product_3d_models.model_key is
  'Type de modèle : modèle provisoire embarqué, ou disposition des faces d''un fichier déposé sans layout.';
comment on column public.product_3d_models.storage_path is
  'Fichier GLB déposé (bucket models-3d) ; null : modèle provisoire embarqué.';

-- Le fichier référencé doit exister dans le bucket.
create or replace function private.product_3d_models_file_exists()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.storage_path is not null and not exists (
    select 1 from storage.objects o where o.bucket_id = 'models-3d' and o.name = new.storage_path
  ) then
    raise exception 'Fichier du modèle 3D introuvable : déposez-le d''abord.' using errcode = '22023';
  end if;
  return new;
end;
$$;
create trigger product_3d_models_file_exists before insert or update on public.product_3d_models
  for each row execute function private.product_3d_models_file_exists();

grant insert (product_id, model_key, storage_path, file_name, file_size, layout) on public.product_3d_models to authenticated;
grant update (product_id, model_key, storage_path, file_name, file_size, layout) on public.product_3d_models to authenticated;
