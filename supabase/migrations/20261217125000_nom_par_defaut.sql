-- Correctif (17/12/2026, retour : « Statistiques : … top_customers … name … expected string, received null »).
-- Un client sans nom ni e-mail (fiche créée par la boutique, C1, ou invité) n'avait pas de nom : les statistiques
-- (meilleurs clients, à relancer, restes à payer) renvoyaient null et la console refusait la page. Le nom affiché
-- devient, dans l'ordre : nom et prénom, e-mail, numéro WhatsApp.
create or replace function private.person_name(p_user uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(nullif(trim(concat_ws(' ', p.last_name, p.first_name)), ''), u.email, p.whatsapp_e164)
  from auth.users u left join public.profiles p on p.id = u.id
  where u.id = p_user;
$$;
