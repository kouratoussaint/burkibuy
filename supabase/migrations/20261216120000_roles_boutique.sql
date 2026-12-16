-- =============================================================================
-- Rôles selon le fonctionnement de la boutique (validé le 16/12/2026)
-- Administrateur, Gérant(e), Vendeur(se) (nouveau), Caissier(ère), Livreur (ex-Responsable livraison).
-- Designer et Responsable production sont désactivés (personnalisation et fabrication en pause) : ils ne
-- s'attribuent plus et leurs titulaires deviennent Vendeur(se). Réactivables avec la personnalisation.
-- =============================================================================

alter table public.roles add column active boolean not null default true;

update public.roles set name = 'Administrateur', description = 'Tout, dont l''équipe, les rôles et les paramètres'
where code = 'super_admin';
update public.roles set name = 'Gérant(e)',
  description = 'Commandes, catalogue, stock, livraisons, clients, statistiques, encaissements' where code = 'manager';
update public.roles set name = 'Caissier(ère)',
  description = 'Captures à vérifier, encaissements, reçus, chiffres du jour' where code = 'caissier';
update public.roles set name = 'Livreur',
  description = 'Ses livraisons et sa tournée, appeler le client, encaisser à la livraison' where code = 'livraison';
update public.roles set active = false,
  description = description || ' (désactivé : personnalisation en pause)' where code in ('designer', 'production');

insert into public.roles (code, name, description, is_system) values
  ('vendeur', 'Vendeur(se)', 'Confirmer et préparer les commandes, stock, clients, encaisser en boutique', true)
on conflict (code) do nothing;
insert into public.role_permissions (role_id, permission_code)
select r.id, p from public.roles r,
  unnest(array['orders.read', 'orders.manage', 'stock.read', 'stock.manage', 'customers.read', 'payments.record']) p
where r.code = 'vendeur'
on conflict do nothing;

-- Titulaires des rôles désactivés : Vendeur(se).
insert into public.user_roles (user_id, role_id)
select distinct ur.user_id, (select id from public.roles where code = 'vendeur')
from public.user_roles ur join public.roles r on r.id = ur.role_id
where r.code in ('designer', 'production')
on conflict (user_id, role_id) do nothing;
delete from public.user_roles ur using public.roles r
where ur.role_id = r.id and r.code in ('designer', 'production');

-- Un rôle désactivé ne s'attribue plus depuis l'application (les scripts d'installation restent libres).
create or replace function private.forbid_inactive_role()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is not null and not (select active from public.roles where id = new.role_id) then
    raise exception 'Ce rôle est désactivé.' using errcode = '22023';
  end if;
  return new;
end;
$$;
revoke all on function private.forbid_inactive_role() from public, anon;
create trigger user_roles_active_only before insert on public.user_roles
  for each row execute function private.forbid_inactive_role();
