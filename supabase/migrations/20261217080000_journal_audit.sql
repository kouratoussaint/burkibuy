-- Lot C7 (17/12/2026) : écran « Journal des opérations » (private.audit_logs) pour le gérant (permission audit.read).
-- Lecture seule ; filtres par domaine, membre, période et texte ; pagination par curseur (id décroissant).
-- Une modification ne montre que les champs changés (sans updated_at ni l'index de recherche).

create or replace function private.audit_entity_label(p_entity text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case p_entity
    when 'public.orders' then 'Commandes'
    when 'public.payments' then 'Paiements'
    when 'public.payment_proofs' then 'Captures de paiement'
    when 'public.cash_handovers' then 'Remises de caisse'
    when 'public.products' then 'Articles'
    when 'public.product_variants' then 'Couleurs et tailles'
    when 'public.product_media' then 'Photos'
    when 'public.product_stock' then 'Stock'
    when 'public.stock_levels' then 'Stock'
    when 'public.categories' then 'Catégories'
    when 'public.promotions' then 'Promotions'
    when 'public.promo_codes' then 'Codes promo'
    when 'public.announcements' then 'Annonces'
    when 'public.home_banners' then 'Bannières'
    when 'public.size_guides' then 'Guides des tailles'
    when 'public.product_reviews' then 'Avis'
    when 'public.return_requests' then 'Retours'
    when 'public.change_requests' then 'Demandes de modification'
    when 'public.app_settings' then 'Paramètres'
    when 'public.notification_templates' then 'Modèles de notification'
    when 'public.profiles' then 'Comptes'
    when 'public.user_roles' then 'Rôles des membres'
    when 'public.roles' then 'Rôles'
    when 'public.role_permissions' then 'Permissions des rôles'
    else replace(p_entity, 'public.', '')
  end;
$$;
revoke all on function private.audit_entity_label(text) from public, anon;

-- Champs changés d'une modification : { champ: [avant, après] }.
create or replace function private.audit_changes(p_before jsonb, p_after jsonb)
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select coalesce(jsonb_object_agg(k, jsonb_build_array(p_before -> k, p_after -> k)), '{}')
  from (select jsonb_object_keys(coalesce(p_after, '{}')) as k
        union select jsonb_object_keys(coalesce(p_before, '{}'))) keys
  where k not in ('updated_at', 'search')
    and (p_before -> k) is distinct from (p_after -> k);
$$;
revoke all on function private.audit_changes(jsonb, jsonb) from public, anon;

create or replace function public.admin_audit_log(
  p_entity text default null,
  p_actor uuid default null,
  p_search text default null,
  p_from date default null,
  p_to date default null,
  p_before bigint default null,
  p_limit integer default 50
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_search text := nullif(btrim(p_search), '');
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 200);
  v_items jsonb;
begin
  if not private.has_permission('audit.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', a.id, 'at', a.created_at, 'actor_id', a.actor_id,
      'actor', coalesce(private.person_name(a.actor_id), case when a.actor_id is null then 'Système' end),
      'action', a.action, 'entity', a.entity, 'entity_label', private.audit_entity_label(a.entity),
      'entity_id', a.entity_id,
      'changes', case when a.action = 'update' then private.audit_changes(a.before, a.after) end,
      'record', case when a.action = 'insert' then a.after - 'search'
                     when a.action = 'delete' then a.before - 'search'
                     when a.action not in ('update') then coalesce(a.after, a.before) end)
    order by a.id desc), '[]')
  into v_items
  from (select * from private.audit_logs l
        where (p_entity is null or l.entity = p_entity)
          and (p_actor is null or l.actor_id = p_actor)
          and (p_before is null or l.id < p_before)
          and (p_from is null or l.created_at >= p_from::timestamp at time zone 'Africa/Ouagadougou')
          and (p_to is null or l.created_at < (p_to + 1)::timestamp at time zone 'Africa/Ouagadougou')
          and (v_search is null or l.entity_id ilike '%' || v_search || '%'
               or coalesce(l.after, l.before)::text ilike '%' || v_search || '%')
        order by l.id desc
        limit v_limit) a;
  return jsonb_build_object(
    'items', v_items,
    'next_before', case when jsonb_array_length(v_items) = v_limit then (v_items -> (v_limit - 1) ->> 'id')::bigint end,
    'entities', (select coalesce(jsonb_agg(jsonb_build_object('entity', e, 'label', private.audit_entity_label(e))
                                           order by private.audit_entity_label(e)), '[]')
                 from (select distinct entity as e from private.audit_logs) x),
    'actors', (select coalesce(jsonb_agg(jsonb_build_object('id', u, 'name', private.person_name(u))
                                         order by private.person_name(u)), '[]')
               from (select distinct user_id as u from public.user_roles) r));
end;
$$;
revoke all on function public.admin_audit_log(text, uuid, text, date, date, bigint, integer) from public, anon;
grant execute on function public.admin_audit_log(text, uuid, text, date, date, bigint, integer) to authenticated;
