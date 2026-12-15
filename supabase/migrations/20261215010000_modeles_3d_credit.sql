-- =============================================================================
-- Jalon 5 · Lot 5.7 — Crédit des modèles 3D déposés (licences type CC BY)
-- Titre, auteur, licence et source lus dans le fichier GLB (asset.extras : convention Sketchfab)
-- au moment du dépôt, enregistrés avec le modèle et affichés sous l'aperçu 3D et dans « Crédits ».
-- =============================================================================
create or replace function private.valid_model_credit(p jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p is null or (
    jsonb_typeof(p) = 'object'
    and not exists (
      select 1 from jsonb_each(p) c
      where c.key not in ('title', 'author', 'license', 'source')
        or jsonb_typeof(c.value) <> 'string'
        or char_length(c.value #>> '{}') > 300
    )
  )
$$;

alter table public.product_3d_models add column credit jsonb check (private.valid_model_credit(credit));
alter table public.product_3d_models drop constraint product_3d_models_file_coherent;
alter table public.product_3d_models add constraint product_3d_models_file_coherent check (
  (storage_path is null and file_name is null and file_size is null and layout is null and credit is null)
  or (storage_path is not null and file_name is not null and file_size is not null
      and split_part(storage_path, '/', 1) = product_id::text)
);
comment on column public.product_3d_models.credit is
  'Crédit du fichier déposé {title, author, license, source}, lu dans le GLB ; affiché au client.';

grant insert (product_id, model_key, storage_path, file_name, file_size, layout, credit) on public.product_3d_models to authenticated;
grant update (product_id, model_key, storage_path, file_name, file_size, layout, credit) on public.product_3d_models to authenticated;
