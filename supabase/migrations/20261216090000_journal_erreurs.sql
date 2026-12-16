-- =============================================================================
-- Jalon 10 · Lot 10.9 — Suivi des plantages de l'application
-- Journal technique des erreurs (message et début de pile, version, plateforme), sans donnée de formulaire.
-- Remplace Crashlytics tant que son plugin Android n'est pas vérifié sur un vrai téléphone. Gardé 90 jours.
-- =============================================================================

create table private.app_errors (
  id          bigint generated always as identity primary key,
  user_id     uuid references auth.users (id) on delete set null,
  app_version text check (char_length(app_version) <= 40),
  platform    text check (char_length(platform) <= 40),
  message     text not null check (char_length(message) <= 1000),
  stack       text check (char_length(stack) <= 4000),
  fatal       boolean not null default false,
  created_at  timestamptz not null default now()
);
create index app_errors_created_idx on private.app_errors (created_at desc);

create or replace function public.report_app_error(p_message text, p_stack text default null, p_version text default null,
                                                   p_platform text default null, p_fatal boolean default false)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then return; end if;
  -- 30 erreurs par utilisateur et par heure au plus (une boucle d'erreurs ne remplit pas le journal).
  if (select count(*) from private.app_errors where user_id = auth.uid() and created_at > now() - interval '1 hour') >= 30 then
    return;
  end if;
  insert into private.app_errors (user_id, app_version, platform, message, stack, fatal)
  values (auth.uid(), left(p_version, 40), left(p_platform, 40), left(coalesce(p_message, '?'), 1000), left(p_stack, 4000),
          coalesce(p_fatal, false));
  delete from private.app_errors where created_at < now() - interval '90 days';
end;
$$;
revoke all on function public.report_app_error(text, text, text, text, boolean) from public, anon;
grant execute on function public.report_app_error(text, text, text, text, boolean) to authenticated;

-- Lecture pour l'équipe technique (audit.read) : dernières erreurs regroupées par message.
create or replace function public.recent_app_errors(p_days integer default 7)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('audit.read') then
    raise exception 'Permission insuffisante.' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(x order by x.last_at desc), '[]') from (
    select message, count(*) as occurrences, count(distinct user_id) as users, max(created_at) as last_at,
           bool_or(fatal) as fatal, max(app_version) as app_version
    from private.app_errors where created_at > now() - make_interval(days => greatest(1, least(p_days, 90)))
    group by message limit 100) x);
end;
$$;
revoke all on function public.recent_app_errors(integer) from public, anon;
grant execute on function public.recent_app_errors(integer) to authenticated;
