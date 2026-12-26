-- =============================================================================
-- Inviter l'équipe depuis l'application (maquettes V5-A-Equipe, Inviter, Prévenir, Invitation, validées le 26/12/2026).
--  * La liste des invitations donne aussi la date de fin, la personne qui a invité et le message à envoyer.
--  * Ce message est réglable : {{roles}}, {{email}} et {{date}} sont remplacés. Vide : le texte de départ.
-- Les droits ne changent pas : inviter, renvoyer et annuler demandent « Équipe » (users.manage).
-- =============================================================================
insert into private.setting_specs (key, kind, is_public, label) values
  ('team.invitation_message', 'long_text', false, 'Message à une personne invitée dans l''équipe')
on conflict (key) do nothing;
insert into public.app_settings (key, value, is_public) values
  ('team.invitation_message', to_jsonb('Bonjour, BurkiBuy vous invite dans son équipe comme {{roles}}. Ouvrez l’application avec l’adresse {{email}}, puis Compte, et acceptez avant le {{date}}.'::text), false)
on conflict (key) do nothing;

create or replace function private.team_invitation_message(p_email text, p_role_codes text[], p_expires_at timestamptz)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select replace(replace(replace(
    coalesce((select nullif(btrim(value #>> '{}'), '') from public.app_settings where key = 'team.invitation_message'),
             'Bonjour, BurkiBuy vous invite dans son équipe comme {{roles}}. Ouvrez l’application avec l’adresse {{email}}, puis Compte, et acceptez avant le {{date}}.'),
    '{{roles}}', coalesce((select regexp_replace(string_agg(r.name, ', ' order by r.name), ', ([^,]+)$', ' et \1')
                           from public.roles r where r.code = any (p_role_codes)), '')),
    '{{email}}', p_email),
    '{{date}}', to_char(p_expires_at at time zone 'Africa/Ouagadougou', 'DD/MM/YYYY'));
$$;
revoke all on function private.team_invitation_message(text, text[], timestamptz) from public, anon, authenticated;

create or replace function public.admin_team_invitations()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_days interval := make_interval(days => greatest(private.setting_int('team.invitation_days', 7), 1));
begin
  if not private.has_permission('users.manage') then
    raise exception 'Permission users.manage requise.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object(
            'id', i.id, 'email', i.email, 'roles', i.role_codes, 'created_at', i.created_at,
            'expires_at', i.created_at + v_days,
            'expired', not private.team_invitation_valid(i.created_at),
            'invited_by', private.person_name(i.invited_by),
            'message', private.team_invitation_message(i.email, i.role_codes, i.created_at + v_days))
            order by i.created_at desc), '[]')
          from public.team_invitations i);
end;
$$;
