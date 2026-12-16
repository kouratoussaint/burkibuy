-- Identité « Nom Prénom » partout (16/12/2026, D68) et identité en une partie acceptée (D69).
--
-- 1. Toutes les fonctions qui assemblaient « prénom nom » (concat_ws(' ', x.first_name, x.last_name)) assemblent
--    désormais « nom prénom ». Réécriture mécanique de leur définition actuelle : même code, seul l'ordre change.
--    L'affichage public des avis (prénom + initiale du nom) n'est pas concerné : il ne suit pas ce motif.
do $$
declare
  f record;
  v_def text;
  v_new text;
  v_count integer := 0;
begin
  for f in
    select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'private') and p.prokind = 'f'
      and p.prosrc ~ 'concat_ws\(''\s*''\s*,\s*([a-z_]+\.)?first_name\s*,\s*([a-z_]+\.)?last_name\s*\)'
  loop
    v_def := pg_get_functiondef(f.oid);
    v_new := regexp_replace(v_def,
      'concat_ws\(''\s*''\s*,\s*([a-z_]+\.)?first_name\s*,\s*([a-z_]+\.)?last_name\s*\)',
      'concat_ws('' '', \2last_name, \1first_name)', 'g');
    if v_new <> v_def then
      execute v_new;
      v_count := v_count + 1;
    end if;
  end loop;
  raise notice 'Nom Prénom : % fonction(s) réécrite(s).', v_count;
end;
$$;

-- 2. Profil complet : WhatsApp et au moins une partie de l'identité (nom ou prénom). Une identité en un seul mot
--    (« Zongo ») suffit ; elle est rangée dans le nom.
create or replace function private.profile_completion()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if coalesce(nullif(trim(new.last_name), ''), nullif(trim(new.first_name), '')) is not null
     and new.whatsapp_e164 is not null then
    new.profile_completed_at := coalesce(new.profile_completed_at, now());
  else
    new.profile_completed_at := null;
  end if;
  return new;
end;
$$;
update public.profiles set updated_at = updated_at
  where profile_completed_at is null and whatsapp_e164 is not null
    and coalesce(nullif(trim(last_name), ''), nullif(trim(first_name), '')) is not null;
