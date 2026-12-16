-- Session invitée sans bruit (16/12/2026, D70). La session invitée (connexion anonyme au premier panier) crée un
-- profil technique : ce n'est pas une inscription. L'équipe n'est plus prévenue « Nouveau client » pour elle ; elle
-- l'est quand le client crée vraiment son compte (session invitée devenue compte, ou inscription directe).
create or replace function private.on_new_customer()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_team uuid;
begin
  if coalesce((select u.is_anonymous from auth.users u where u.id = new.id), false) then
    return null;
  end if;
  for v_team in select private.users_with_permission('customers.read') loop
    perform private.notify(v_team, 'team.customer.created', '{}', '{}');
  end loop;
  return null;
end;
$$;

-- Session invitée devenue compte (e-mail confirmé, D52) : c'est là que naît le client inscrit.
create or replace function private.on_guest_upgraded()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_team uuid;
begin
  if old.is_anonymous and not new.is_anonymous then
    for v_team in select private.users_with_permission('customers.read') loop
      perform private.notify(v_team, 'team.customer.created', '{}', '{}');
    end loop;
  end if;
  return null;
end;
$$;
revoke all on function private.on_guest_upgraded() from public;
drop trigger if exists auth_users_guest_upgraded on auth.users;
create trigger auth_users_guest_upgraded after update of is_anonymous on auth.users
  for each row execute function private.on_guest_upgraded();
