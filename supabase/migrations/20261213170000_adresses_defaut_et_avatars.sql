-- =============================================================================
-- MON MOOD. — Jalon 2 : adresse par défaut atomique et photos de profil
-- Écrans « Compléter mon profil » et « Mes adresses » validés le 13/12/2026.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Adresse par défaut : changement en une seule transaction
-- -----------------------------------------------------------------------------
-- L'index unique addresses_one_default_idx garantit au plus une adresse par
-- défaut. Cette fonction retire l'ancienne puis pose la nouvelle, de façon
-- atomique. SECURITY INVOKER : la RLS limite l'action aux adresses du client.
create or replace function public.set_default_address(p_address_id uuid)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if not exists (
    select 1 from public.addresses where id = p_address_id and user_id = (select auth.uid())
  ) then
    raise exception 'Adresse introuvable.' using errcode = 'P0002';
  end if;

  update public.addresses set is_default = false
  where user_id = (select auth.uid()) and is_default and id <> p_address_id;

  update public.addresses set is_default = true where id = p_address_id;
end;
$$;

revoke all on function public.set_default_address(uuid) from public, anon;
grant execute on function public.set_default_address(uuid) to authenticated;

-- La première adresse d'un client devient automatiquement l'adresse par défaut.
create or replace function private.first_address_is_default()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if not exists (select 1 from public.addresses where user_id = new.user_id) then
    new.is_default := true;
  end if;
  return new;
end;
$$;
revoke all on function private.first_address_is_default() from public, anon, authenticated;

create trigger addresses_first_default before insert on public.addresses
  for each row execute function private.first_address_is_default();

-- -----------------------------------------------------------------------------
-- 2. Photos de profil : bucket privé « avatars »
-- -----------------------------------------------------------------------------
-- Chemin imposé : <identifiant du client>/<fichier>. Taille maximale 2 Mo,
-- formats JPEG, PNG, WebP. Lecture par URL signée uniquement.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', false, 2097152, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update
  set public = excluded.public,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

create policy "avatars: lecture propre ou customers.read" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'avatars'
    and (
      (storage.foldername(name))[1] = (select auth.uid())::text
      or (select private.has_permission('customers.read'))
    )
  );

create policy "avatars: dépôt dans son dossier" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

create policy "avatars: remplacement dans son dossier" on storage.objects
  for update to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text)
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

create policy "avatars: suppression dans son dossier" on storage.objects
  for delete to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- Le chemin enregistré dans le profil doit être dans le dossier du client.
alter table public.profiles
  add constraint profiles_avatar_path_owner
  check (avatar_path is null or split_part(avatar_path, '/', 1) = id::text);
