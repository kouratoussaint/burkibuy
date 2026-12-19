-- Lot S1 : private.wake_url sans requête littérale sur le schéma net (absent sans pg_net : le lint de la base la
-- signalait). Même comportement : réveil avec le secret interne, sans effet si pg_net n'est pas installé.
create or replace function private.wake_url(p_url text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_url is not null and exists (select 1 from pg_extension where extname = 'pg_net') then
    begin
      execute format('select %I.http_post(url := $1, body := %L::jsonb, headers := $2)', 'net', '{}')
        using p_url, jsonb_build_object('Content-Type', 'application/json',
                                        'x-mm-wake', (select value from private.security_secrets where name = 'wake'));
    exception when others then
      null;
    end;
  end if;
end;
$$;
revoke all on function private.wake_url(text) from public, anon, authenticated;
