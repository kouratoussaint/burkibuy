-- Lot S1 : private.wake_url lit le schéma de pg_net dans le catalogue (requête non constante, que le lint de la base
-- ne tente plus de résoudre quand pg_net est absent). Même comportement.
create or replace function private.wake_url(p_url text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_schema text := (select n.nspname::text from pg_extension e join pg_namespace n on n.oid = e.extnamespace
                    where e.extname = 'pg_net');
begin
  if p_url is not null and v_schema is not null then
    begin
      execute format('select %I.http_post(url := $1, body := %L::jsonb, headers := $2)', v_schema, '{}')
        using p_url, jsonb_build_object('Content-Type', 'application/json',
                                        'x-mm-wake', (select value from private.security_secrets where name = 'wake'));
    exception when others then
      null;
    end;
  end if;
end;
$$;
revoke all on function private.wake_url(text) from public, anon, authenticated;
