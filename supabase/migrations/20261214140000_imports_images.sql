-- =============================================================================
-- Jalon 4 · Lot 4.4 — Imports d'images des clients (M14 validée le 14/12/2026 ;
-- Lot 07 §4 « conserver l'original importé séparément » ; Lot 06 §6 uploads)
--
-- Chaque import = un asset : l'original (tel qu'envoyé après l'éventuelle conversion
-- HEIC → JPEG et réduction au-delà de 8 000 px faites sur le téléphone) et une copie
-- allégée pour l'éditeur, dans le bucket privé « user-uploads », sous
--   <identifiant du client>/<identifiant de l'asset>/original.<ext>
--   <identifiant du client>/<identifiant de l'asset>/apercu.<ext>
-- L'original n'est jamais remplacé. Les règles M14 sont vérifiées par le serveur
-- (formats, 15 Mo, 300 px minimum, 8 000 px maximum, droits confirmés).
-- =============================================================================

-- 1. Bucket privé ------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('user-uploads', 'user-uploads', false, 15728640, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update
  set public = excluded.public,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- 2. Assets --------------------------------------------------------------------------
create table public.assets (
  id                  uuid primary key,
  owner_id            uuid not null default auth.uid() references auth.users (id) on delete cascade,
  kind                text not null default 'upload' check (kind in ('upload')),
  bucket              text not null default 'user-uploads' check (bucket = 'user-uploads'),
  path                text not null unique,
  preview_path        text not null unique,
  mime                text not null check (mime in ('image/jpeg', 'image/png', 'image/webp')),
  preview_mime        text not null check (preview_mime in ('image/jpeg', 'image/png')),
  width_px            integer not null check (width_px between 1 and 8000),
  height_px           integer not null check (height_px between 1 and 8000),
  bytes               bigint not null check (bytes between 1 and 15728640),
  sha256              text not null check (sha256 ~ '^[0-9a-f]{64}$'),
  -- M14 : case obligatoire « Je détiens les droits sur cette image ou j'ai l'autorisation ».
  rights_confirmed_at timestamptz not null,
  -- Pas de détection automatique au MVP : la revue humaine contrôle avant fabrication.
  scan_status         text not null default 'not_scanned' check (scan_status in ('not_scanned')),
  created_at          timestamptz not null default now(),
  check (least(width_px, height_px) >= 300),
  check (split_part(path, '/', 1) = owner_id::text and split_part(path, '/', 2) = id::text),
  check (split_part(preview_path, '/', 1) = owner_id::text and split_part(preview_path, '/', 2) = id::text)
);
comment on table public.assets is
  'Images importées par les clients (M14). Original conservé tel quel ; copie allégée pour l''éditeur.';
create index assets_owner_idx on public.assets (owner_id, created_at desc);

alter table public.assets enable row level security;
-- Lecture : le propriétaire (l'équipe : via les commandes, jalon 5).
create policy "assets: lecture propre" on public.assets
  for select to authenticated using (owner_id = (select auth.uid()));
-- Enregistrement (par register_upload) : ses propres fichiers, réellement déposés, à la
-- taille annoncée, droits confirmés à l'instant. Ni modification ni suppression.
create policy "assets: enregistrement de ses imports" on public.assets
  for insert to authenticated
  with check (
    owner_id = (select auth.uid())
    and rights_confirmed_at > now() - interval '5 minutes'
    and exists (
      select 1 from storage.objects o
      where o.bucket_id = 'user-uploads' and o.name = path
        and coalesce((o.metadata ->> 'size')::bigint, bytes) = bytes
    )
    and exists (select 1 from storage.objects o where o.bucket_id = 'user-uploads' and o.name = preview_path)
  );
revoke all on public.assets from anon, authenticated;
grant select, insert on public.assets to authenticated;

create trigger audit_assets after insert or update or delete on public.assets
  for each row execute function private.audit_row();
create or replace function private.asset_immutable()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'Un import enregistré ne se modifie pas.' using errcode = '42501';
end;
$$;
create trigger assets_immutable before update on public.assets
  for each row execute function private.asset_immutable();

-- 3. Règles du bucket (après la table : la suppression la consulte) -------------------
-- Lecture : le propriétaire. L'équipe y accédera quand une commande référencera l'asset
-- (jalon 5, revue humaine), par une règle dédiée.
create policy "user-uploads: lecture propre" on storage.objects
  for select to authenticated
  using (bucket_id = 'user-uploads' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- Dépôt dans son dossier uniquement, deux niveaux : <client>/<asset>/<fichier>.
create policy "user-uploads: dépôt dans son dossier" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'user-uploads'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and array_length(storage.foldername(name), 1) = 2
    and (storage.foldername(name))[2] ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  );

-- Aucune règle de mise à jour : un original n'est jamais remplacé.
-- Suppression : le propriétaire, tant que l'asset n'est pas enregistré (import abandonné).
create policy "user-uploads: suppression d'un import non enregistré" on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'user-uploads'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and not exists (
      select 1 from public.assets a
      where a.id::text = (storage.foldername(name))[2]
    )
  );

-- 4. Enregistrement d'un import -----------------------------------------------------------
-- Limite technique anti-abus (Lot 06 §6 « fréquence des uploads ») : 60 imports par heure
-- et par client. Paramètre technique, ajustable ; ce n'est pas une règle commerciale.
create or replace function public.register_upload(
  p_asset_id uuid,
  p_mime text,
  p_preview_mime text,
  p_width_px integer,
  p_height_px integer,
  p_bytes bigint,
  p_sha256 text,
  p_rights_confirmed boolean
)
returns public.assets
language plpgsql
-- Droits de l'appelant : la fonction ne voit que ses fichiers (RLS de storage.objects)
-- et l'insertion passe par la règle « enregistrement de ses imports ».
security invoker
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_ext text;
  v_preview_ext text;
  v_path text;
  v_preview_path text;
  v_size bigint;
  v_row public.assets;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  if not coalesce(p_rights_confirmed, false) then
    raise exception 'Confirmez que vous détenez les droits sur cette image.' using errcode = '22023';
  end if;
  v_ext := case p_mime when 'image/jpeg' then 'jpg' when 'image/png' then 'png' when 'image/webp' then 'webp' end;
  v_preview_ext := case p_preview_mime when 'image/jpeg' then 'jpg' when 'image/png' then 'png' end;
  if v_ext is null or v_preview_ext is null then
    raise exception 'Format non accepté : JPEG, PNG ou WebP uniquement.' using errcode = '22023';
  end if;
  if p_bytes is null or p_bytes > 15728640 then
    raise exception 'Image trop lourde : 15 Mo au maximum.' using errcode = '22023';
  end if;
  if least(p_width_px, p_height_px) < 300 then
    raise exception 'Image trop petite : 300 pixels au minimum sur le plus petit côté.' using errcode = '22023';
  end if;
  if greatest(p_width_px, p_height_px) > 8000 then
    raise exception 'Image trop grande : 8 000 pixels au maximum.' using errcode = '22023';
  end if;
  if (select count(*) from public.assets where owner_id = v_uid and created_at > now() - interval '1 hour') >= 60 then
    raise exception 'Trop d''imports en peu de temps : réessayez dans quelques minutes.' using errcode = '54000';
  end if;

  v_path := v_uid || '/' || p_asset_id || '/original.' || v_ext;
  v_preview_path := v_uid || '/' || p_asset_id || '/apercu.' || v_preview_ext;

  -- Les deux fichiers doivent avoir été déposés ; la taille déclarée doit être la vraie.
  select (o.metadata ->> 'size')::bigint into v_size
  from storage.objects o where o.bucket_id = 'user-uploads' and o.name = v_path;
  if not found then
    raise exception 'Fichier original introuvable : relancez l''import.' using errcode = 'P0002';
  end if;
  if v_size is not null and v_size <> p_bytes then
    raise exception 'Le fichier reçu ne correspond pas à l''import.' using errcode = '22023';
  end if;
  if not exists (select 1 from storage.objects o where o.bucket_id = 'user-uploads' and o.name = v_preview_path) then
    raise exception 'Copie allégée introuvable : relancez l''import.' using errcode = 'P0002';
  end if;

  insert into public.assets (id, owner_id, path, preview_path, mime, preview_mime, width_px, height_px, bytes, sha256,
                             rights_confirmed_at)
  values (p_asset_id, v_uid, v_path, v_preview_path, p_mime, p_preview_mime, p_width_px, p_height_px, p_bytes,
          lower(p_sha256), now())
  returning * into v_row;
  return v_row;
exception
  when unique_violation then
    raise exception 'Cet import est déjà enregistré.' using errcode = '23505';
end;
$$;
revoke all on function public.register_upload(uuid, text, text, integer, integer, bigint, text, boolean) from public, anon;
grant execute on function public.register_upload(uuid, text, text, integer, integer, bigint, text, boolean) to authenticated;
