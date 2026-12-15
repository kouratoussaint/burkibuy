-- Lot 9.3 : CGU et politique de confidentialité (version 2026-12-15, source docs/legal/*.md).
-- Chaque compte accepte la version en vigueur (legal.terms_version, réglage public) ; l'application demande une
-- nouvelle acceptation dès que la version change.

update public.app_settings set value = '"2026-12-15"'::jsonb where key = 'legal.terms_version';

create or replace function public.accept_terms(p_version text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_current text := (select value #>> '{}' from public.app_settings where key = 'legal.terms_version');
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  if p_version is distinct from v_current then
    raise exception 'Les conditions ont changé : relisez la dernière version avant de l''accepter.' using errcode = '22023';
  end if;
  update public.profiles set terms_version = v_current, terms_accepted_at = now() where id = v_uid;
  return v_current;
end;
$$;
revoke all on function public.accept_terms(text) from public, anon;
grant execute on function public.accept_terms(text) to authenticated;
