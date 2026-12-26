-- =============================================================================
-- Réveil des expéditeurs (e-mails et notifications) : les messages restaient en attente.
-- pg_net s'installe dans le schéma « extensions » mais crée ses fonctions dans « net ». private.wake_url cherchait
-- http_post dans le schéma de l'extension, ne la trouvait pas, et l'erreur était ignorée. On cherche la fonction.
-- =============================================================================
create or replace function private.wake_url(p_url text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_schema text := (select n.nspname::text from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid = p.pronamespace
                    where p.proname = 'http_post' and n.nspname in ('net', 'extensions')
                    order by n.nspname = 'net' desc limit 1);
begin
  if p_url is not null and v_schema is not null then
    begin
      execute format('select %I.http_post(url := $1, body := %L::jsonb, headers := $2)', v_schema, '{}')
        using p_url, jsonb_build_object('Content-Type', 'application/json',
                                        'x-mm-wake', (select value from private.security_secrets where name = 'wake'));
    exception when others then
      -- Un réveil manqué ne bloque jamais une commande ; il laisse une trace dans le journal de la base.
      raise warning 'Réveil de l''expéditeur impossible (%)', sqlstate;
    end;
  end if;
end;
$$;
revoke all on function private.wake_url(text) from public, anon, authenticated;
