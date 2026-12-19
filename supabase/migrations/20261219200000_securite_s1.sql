-- Lot S1 : corrections de l'audit de sécurité du 19/12/2026 (D114).
-- M2 secret de réveil des fonctions serveur · M3 tendances de recherche · F1 purge et quota des imports ·
-- F2 rôles et permissions · F4 droits par défaut · F6 listes des stockages publics · F8 codes promo.

-- ─── Secrets internes (jamais lisibles par l'API) ──────────────────────────────────────────────────────────────
create table private.security_secrets (
  name text primary key,
  value text not null,
  created_at timestamptz not null default now()
);
revoke all on private.security_secrets from public, anon, authenticated;
insert into private.security_secrets (name, value) values
  ('wake', replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '')),
  ('pepper', replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''));

create or replace function private.is_super_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.user_roles ur
    join public.roles r on r.id = ur.role_id
    join public.profiles p on p.id = ur.user_id
    where ur.user_id = (select auth.uid()) and r.code = 'super_admin' and p.status = 'active'
  );
$$;
revoke all on function private.is_super_admin() from public, anon;

-- Clé d'appelant : le compte (même invité) ou, sans session, l'adresse IP hachée avec un sel secret et le jour.
-- L'adresse elle-même n'est jamais enregistrée.
create or replace function private.client_ip_key()
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_headers jsonb;
  v_ip text;
begin
  begin
    v_headers := nullif(current_setting('request.headers', true), '')::jsonb;
  exception when others then
    v_headers := null;
  end;
  v_ip := nullif(btrim(coalesce(v_headers ->> 'cf-connecting-ip', split_part(v_headers ->> 'x-forwarded-for', ',', 1))), '');
  if v_ip is null then
    return null;
  end if;
  return 'ip:' || md5((select value from private.security_secrets where name = 'pepper') || current_date::text || v_ip);
end;
$$;
revoke all on function private.client_ip_key() from public, anon, authenticated;

create or replace function private.client_key()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce('u:' || (select auth.uid())::text, private.client_ip_key());
$$;
revoke all on function private.client_key() from public, anon, authenticated;

-- ─── M2 : réveil des fonctions serveur avec un secret ─────────────────────────────────────────────────────────
create or replace function private.wake_url(p_url text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_url is not null and exists (select 1 from pg_extension where extname = 'pg_net') then
    begin
      execute 'select net.http_post(url := $1, body := ''{}''::jsonb, headers := $2)'
        using p_url, jsonb_build_object('Content-Type', 'application/json',
                                        'x-mm-wake', (select value from private.security_secrets where name = 'wake'));
    exception when others then
      null;
    end;
  end if;
end;
$$;
revoke all on function private.wake_url(text) from public, anon, authenticated;

create or replace function private.wake_push_sender()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.wake_url((select value #>> '{}' from public.app_settings where key = 'push.sender_url'));
  return null;
end;
$$;
revoke all on function private.wake_push_sender() from public, anon, authenticated;

create or replace function private.wake_admin_mailer()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.wake_url((select value #>> '{}' from public.app_settings where key = 'admin_email.sender_url'));
  return null;
end;
$$;
revoke all on function private.wake_admin_mailer() from public, anon, authenticated;

-- Vérification par les fonctions serveur (clé serveur seulement).
create or replace function public.wake_check(p_secret text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(p_secret, '') <> '' and p_secret = (select value from private.security_secrets where name = 'wake');
$$;
revoke all on function public.wake_check(text) from public, anon, authenticated;
grant execute on function public.wake_check(text) to service_role;

-- La tâche quotidienne réveille l'expéditeur des e-mails par la base (le secret ne sort pas).
create or replace function public.mail_daily()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_client integer;
  v_team integer;
begin
  delete from private.client_email_outbox where created_at < now() - interval '12 months';
  get diagnostics v_client = row_count;
  delete from private.admin_email_outbox where created_at < now() - interval '12 months';
  get diagnostics v_team = row_count;
  perform private.wake_url((select value #>> '{}' from public.app_settings where key = 'admin_email.sender_url'));
  return jsonb_build_object('purged', v_client + v_team,
                            'pending', (select count(*) from private.client_email_outbox where status = 'pending'));
end;
$$;
revoke all on function public.mail_daily() from public, anon, authenticated;
grant execute on function public.mail_daily() to service_role;

-- ─── M3 : tendances de recherche ─────────────────────────────────────────────────────────────────────────────
-- Texte sans accents ni ponctuation, comme la recherche de l'application (foldText).
create or replace function private.fold_text(p text)
returns text
language sql
immutable
set search_path = ''
as $$
  select btrim(regexp_replace(
    translate(lower(coalesce(p, '')),
              'àâäáãåçéèêëíìîïñóòôöõúùûüýÿœæ',
              'aaaaaaceeeeiiiinooooouuuuyyoa'),
    '[^a-z0-9]+', ' ', 'g'));
$$;
revoke all on function private.fold_text(text) from public, anon, authenticated;

-- Un mot compte s'il trouve au moins un article en ligne (nom, catégorie ou description), comme dans l'application.
create or replace function private.search_term_matches(p_term text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  with w as (
    select x from unnest(string_to_array(private.fold_text(p_term), ' ')) x where char_length(x) >= 2
  )
  select exists (select 1 from w) and exists (
    select 1
    from public.products p
    left join public.categories c on c.id = p.category_id
    where private.product_is_public(p.id)
      and not exists (
        select 1 from w
        where not exists (
          select 1
          from unnest(string_to_array(private.fold_text(p.name || ' ' || coalesce(c.name, '') || ' '
                                                        || coalesce(p.description, '')), ' ')) t
          where t <> '' and (t like w.x || '%' or (char_length(t) >= 3 and w.x like t || '%'))
        )
      )
  );
$$;
revoke all on function private.search_term_matches(text) from public, anon, authenticated;

create table private.search_hidden (
  term text primary key,
  hidden_by uuid references public.profiles (id) on delete set null,
  hidden_at timestamptz not null default now()
);
revoke all on private.search_hidden from public, anon, authenticated;

-- Une recherche par appareil (compte ou adresse hachée) et par jour.
create table private.search_seen (
  term text not null,
  day date not null default current_date,
  who text not null,
  primary key (term, day, who)
);
revoke all on private.search_seen from public, anon, authenticated;

create or replace function public.log_search(p_term text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v text := lower(regexp_replace(btrim(coalesce(p_term, '')), '\s+', ' ', 'g'));
  v_who text := private.client_key();
  v_new integer;
begin
  if char_length(v) < 2 or char_length(v) > 40 or v ~ '[0-9]{6,}' or v ~ '@' then
    return; -- trop court, trop long, ou ressemble à un numéro ou une adresse e-mail : non compté
  end if;
  if v_who is null or exists (select 1 from private.search_hidden where term = v)
     or not private.search_term_matches(v) then
    return; -- appelant inconnu, mot masqué par l'équipe, ou mot qui ne trouve aucun article
  end if;
  insert into private.search_seen (term, who) values (v, v_who) on conflict do nothing;
  get diagnostics v_new = row_count;
  if v_new = 0 then
    return; -- déjà compté aujourd'hui pour cet appareil
  end if;
  insert into private.search_terms (term) values (v)
  on conflict (term, day) do update set hits = private.search_terms.hits + 1;
  delete from private.search_terms where day < current_date - 30;
  delete from private.search_seen where day < current_date - 1;
end;
$$;
revoke all on function public.log_search(text) from public;
grant execute on function public.log_search(text) to anon, authenticated;

create or replace function public.trending_searches(p_limit integer default 8)
returns setof text
language sql
stable
security definer
set search_path = ''
as $$
  select s.term from private.search_terms s
  where s.day >= current_date - 7
    and not exists (select 1 from private.search_hidden h where h.term = s.term)
  group by s.term having sum(s.hits) >= 3
  order by sum(s.hits) desc, s.term
  limit greatest(1, least(p_limit, 20));
$$;
revoke all on function public.trending_searches(integer) from public;
grant execute on function public.trending_searches(integer) to anon, authenticated;

-- Console : mots cherchés sur 7 jours (et mots masqués), avec le bouton « Masquer ce mot ».
create or replace function public.admin_search_trends()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission catalog.manage requise.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'terms', coalesce((
      select jsonb_agg(jsonb_build_object('term', t.term, 'hits', t.hits, 'shown', t.hits >= 3) order by t.hits desc, t.term)
      from (select s.term, sum(s.hits)::integer as hits from private.search_terms s
            where s.day >= current_date - 7
              and not exists (select 1 from private.search_hidden h where h.term = s.term)
            group by s.term order by 2 desc, 1 limit 30) t), '[]'::jsonb),
    'hidden', coalesce((
      select jsonb_agg(jsonb_build_object('term', h.term, 'hidden_at', h.hidden_at,
                                          'hidden_by', private.person_name(h.hidden_by)) order by h.hidden_at desc)
      from private.search_hidden h), '[]'::jsonb));
end;
$$;
revoke all on function public.admin_search_trends() from public, anon;

create or replace function public.admin_set_search_term_hidden(p_term text, p_hidden boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v text := lower(regexp_replace(btrim(coalesce(p_term, '')), '\s+', ' ', 'g'));
begin
  if not private.has_permission('catalog.manage') then
    raise exception 'Permission catalog.manage requise.' using errcode = '42501';
  end if;
  if char_length(v) < 1 or char_length(v) > 40 then
    raise exception 'Mot invalide.' using errcode = '22023';
  end if;
  if p_hidden then
    insert into private.search_hidden (term, hidden_by) values (v, auth.uid()) on conflict (term) do nothing;
  else
    delete from private.search_hidden where term = v;
  end if;
end;
$$;
revoke all on function public.admin_set_search_term_hidden(text, boolean) from public, anon;

-- ─── F1 : imports d'images : quota et purge des fichiers jamais enregistrés ──────────────────────────────────
create or replace function private.user_upload_quota_ok()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select count(*) from storage.objects o
          where o.bucket_id = 'user-uploads'
            and (storage.foldername(o.name))[1] = (select auth.uid())::text
            and o.created_at > now() - interval '24 hours') < 100;
$$;
revoke all on function private.user_upload_quota_ok() from public, anon;
grant execute on function private.user_upload_quota_ok() to authenticated;

drop policy "user-uploads: dépôt dans son dossier" on storage.objects;
create policy "user-uploads: dépôt dans son dossier" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'user-uploads'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and array_length(storage.foldername(name), 1) = 2
    and (storage.foldername(name))[2] ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    and (select private.user_upload_quota_ok())
  );

-- Chaque jour : les imports jamais enregistrés depuis plus de 24 h partent à l'effacement (tâche erase-files).
create or replace function public.uploads_daily()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count integer;
begin
  insert into private.pending_file_erasure (bucket, path)
  select 'user-uploads', o.name
  from storage.objects o
  where o.bucket_id = 'user-uploads'
    and o.created_at < now() - interval '24 hours'
    and not exists (select 1 from public.assets a where a.id::text = (storage.foldername(o.name))[2])
    and not exists (select 1 from private.pending_file_erasure e where e.bucket = 'user-uploads' and e.path = o.name);
  get diagnostics v_count = row_count;
  return jsonb_build_object('orphans', v_count);
end;
$$;
revoke all on function public.uploads_daily() from public, anon, authenticated;
grant execute on function public.uploads_daily() to service_role;

-- ─── F4 : droits par défaut trop larges (TRUNCATE, REFERENCES, TRIGGER) ──────────────────────────────────────
do $$
declare
  t record;
begin
  for t in select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'public' and c.relkind in ('r', 'p', 'v', 'm', 'f')
  loop
    execute format('revoke truncate, references, trigger on public.%I from anon, authenticated', t.relname);
  end loop;
end;
$$;
alter default privileges in schema public revoke truncate, references, trigger on tables from anon, authenticated;

-- ─── F6 : les stockages publics ne se listent plus (les fichiers restent servis par leur adresse) ───────────
drop policy "catalog-public: lecture" on storage.objects;
create policy "catalog-public: lecture équipe" on storage.objects
  for select to authenticated
  using (bucket_id = 'catalog-public' and (select private.has_permission('catalog.manage')));
drop policy "models-3d: lecture" on storage.objects;
create policy "models-3d: lecture équipe" on storage.objects
  for select to authenticated
  using (bucket_id = 'models-3d' and (select private.has_permission('zones.manage')));

-- ─── F8 : codes promo ────────────────────────────────────────────────────────────────────────────────────────
alter table private.promo_checks add column id bigint generated always as identity primary key,
  add column code text, add column ok boolean not null default false,
  add column ip_key text;
create index promo_checks_ip_idx on private.promo_checks (ip_key, at) where ip_key is not null;

create or replace function public.check_promo_code(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_ip text := private.client_ip_key();
  v_total integer := 0;
  v_check bigint;
  r record;
  v_item record;
  v_quote jsonb;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  -- Essais limités pour qu'on ne devine pas les codes : 10 par heure par compte, 30 par heure par connexion
  -- (sessions invitées multiples).
  if (select count(*) from private.promo_checks where user_id = v_uid and at > now() - interval '1 hour') >= 10
     or (v_ip is not null and (select count(*) from private.promo_checks
                               where ip_key = v_ip and at > now() - interval '1 hour') >= 30) then
    raise exception 'Trop d''essais de code promo. Réessayez dans une heure.' using errcode = '22023';
  end if;
  insert into private.promo_checks (user_id, code, ip_key) values (v_uid, upper(btrim(coalesce(p_code, ''))), v_ip)
  returning id into v_check;
  delete from private.promo_checks where at < now() - interval '7 days';
  for v_item in
    select i.*, (select jsonb_agg(jsonb_build_object('variant_id', l.variant_id, 'quantity', l.quantity))
                 from public.cart_item_lines l where l.cart_item_id = i.id) as lines
    from public.cart_items i where i.owner_id = v_uid
  loop
    begin
      v_quote := private.compute_quote_core(v_item.product_id, coalesce(v_item.lines, '[]'), null,
        v_item.creation_version_id, v_item.template_version_id, v_item.techniques, false);
      v_total := v_total + (v_quote ->> 'total_fcfa')::integer;
    exception when others then
      null;
    end;
  end loop;
  -- Le refus est renvoyé (et non levé) pour que l'essai reste compté.
  begin
    select * into r from private.promo_discount(p_code, v_total, v_uid);
  exception when sqlstate '22023' then
    return jsonb_build_object('error', sqlerrm, 'items_total_fcfa', v_total);
  end;
  update private.promo_checks set ok = true where id = v_check;
  return jsonb_build_object('code', r.code, 'discount_fcfa', r.discount, 'items_total_fcfa', v_total);
end;
$$;
revoke all on function public.check_promo_code(text) from public, anon;
grant execute on function public.check_promo_code(text) to authenticated;

-- Une commande n'accepte qu'un code vérifié dans le panier (moins de 24 h) : on ne devine pas un code en commandant.
create or replace function private.promo_checked(p_uid uuid, p_code text)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if nullif(btrim(coalesce(p_code, '')), '') is not null and not exists (
    select 1 from private.promo_checks
    where user_id = p_uid and ok and code = upper(btrim(p_code)) and at > now() - interval '24 hours'
  ) then
    raise exception 'Validez d''abord le code promo dans le récapitulatif de la commande.' using errcode = '22023';
  end if;
end;
$$;
revoke all on function private.promo_checked(uuid, text) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.place_order(p_idempotency_key uuid, p_fulfillment fulfillment_mode, p_address_id uuid DEFAULT NULL::uuid, p_note text DEFAULT NULL::text, p_expected_total_fcfa integer DEFAULT NULL::integer, p_promo_code text DEFAULT NULL::text, p_loyalty jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_uid uuid := auth.uid();
  v_result jsonb;
  v_order public.orders;
  r record;
begin
  if v_uid is null then
    raise exception 'Connexion requise.' using errcode = '42501';
  end if;
  if p_loyalty is null or jsonb_typeof(p_loyalty) <> 'object' then
    perform private.promo_checked(v_uid, p_promo_code);
    return private.place_order_fi(p_idempotency_key, p_fulfillment, p_address_id, p_note, p_expected_total_fcfa, p_promo_code);
  end if;
  if coalesce((select is_anonymous from auth.users where id = v_uid), false) then
    raise exception 'Créez votre compte pour utiliser vos points.' using errcode = '22023';
  end if;
  if nullif(btrim(p_promo_code), '') is not null and not coalesce((private.loyalty_cfg() ->> 'with_promo')::boolean, false) then
    raise exception 'Les points ne se cumulent pas avec un code promo : choisissez l''un ou l''autre.' using errcode = '22023';
  end if;
  perform private.promo_checked(v_uid, p_promo_code);
  v_result := private.place_order_fi(p_idempotency_key, p_fulfillment, p_address_id, p_note, null, p_promo_code);
  if (v_result ->> 'replayed')::boolean then
    return v_result;
  end if;
  select * into v_order from public.orders where id = (v_result ->> 'id')::uuid for update;
  select * into r from private.loyalty_reward(v_uid, v_order.id, p_loyalty);
  r.discount := least(r.discount, v_order.items_total_fcfa - v_order.discount_fcfa);
  update public.orders set discount_fcfa = discount_fcfa + r.discount, loyalty_points_used = r.points,
                           loyalty_discount_fcfa = r.discount, total_fcfa = total_fcfa - r.discount,
                           loyalty_reward = jsonb_strip_nulls(jsonb_build_object('variant_id', p_loyalty ->> 'variant_id',
                                                                                 'points', r.points, 'tier', p_loyalty -> 'tier'))
   where id = v_order.id returning * into v_order;
  insert into public.loyalty_ledger (user_id, kind, points, order_id, label, created_by)
  values (v_uid, 'used', -r.points, v_order.id, 'Réduction utilisée · ' || v_order.number || ' (' || r.product_name || ')', v_uid);
  if p_expected_total_fcfa is not null and p_expected_total_fcfa <> v_order.total_fcfa then
    raise exception 'Le total a changé (nouveau total : % FCFA). Vérifiez votre panier avant de valider.',
      v_order.total_fcfa using errcode = '22023';
  end if;
  return v_result || jsonb_build_object('total_fcfa', v_order.total_fcfa, 'discount_fcfa', v_order.discount_fcfa,
                                        'loyalty_points_used', r.points, 'loyalty_discount_fcfa', r.discount);
end;
$$;

CREATE OR REPLACE FUNCTION public.set_role_permissions(p_role_code text, p_permission_codes text[])
 RETURNS SETOF text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_role_id uuid;
  v_codes   text[] := coalesce(p_permission_codes, '{}');
  v_unknown text;
begin
  if not private.has_permission('roles.manage') then
    raise exception 'Permission roles.manage requise.' using errcode = '42501';
  end if;

  if p_role_code = 'super_admin' then
    raise exception 'Le rôle super_admin possède toutes les permissions et ne se modifie pas.' using errcode = '22023';
  end if;

  select id into v_role_id from public.roles where code = p_role_code;
  if v_role_id is null then
    raise exception 'Rôle inconnu : %', p_role_code using errcode = 'P0002';
  end if;

  select c into v_unknown
  from unnest(v_codes) as c
  where c not in (select code from public.permissions)
  limit 1;
  if v_unknown is not null then
    raise exception 'Permission inconnue : %', v_unknown using errcode = '22023';
  end if;

  -- S1 (F2) : hors super administrateur, on ne donne ni ne retire que des permissions que l'on a soi-même.
  if not private.is_super_admin() then
    select c into v_unknown
    from (
      select c from unnest(v_codes) c
      except select rp.permission_code from public.role_permissions rp where rp.role_id = v_role_id
      union
      select rp.permission_code from public.role_permissions rp where rp.role_id = v_role_id and rp.permission_code <> all (v_codes)
    ) d(c)
    where not private.has_permission(c)
    order by c
    limit 1;
    if v_unknown is not null then
      raise exception 'Vous ne pouvez donner ou retirer que des permissions que vous avez (« % »).', v_unknown
        using errcode = '42501';
    end if;
  end if;

  delete from public.role_permissions
  where role_id = v_role_id and permission_code <> all (v_codes);

  insert into public.role_permissions (role_id, permission_code)
  select v_role_id, c from unnest(v_codes) as c
  on conflict do nothing;

  return query
    select permission_code from public.role_permissions where role_id = v_role_id order by 1;
end;
$$;

CREATE OR REPLACE FUNCTION public.set_user_roles(p_user_id uuid, p_role_codes text[])
 RETURNS SETOF text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $$
declare
  v_actor      uuid := auth.uid();
  v_codes      text[] := coalesce(p_role_codes, '{}');
  v_unknown    text;
  v_super_id   uuid;
  v_had_super  boolean;
  v_gets_super boolean;
begin
  if not private.has_permission('users.manage') then
    raise exception 'Permission users.manage requise.' using errcode = '42501';
  end if;

  if not exists (select 1 from public.profiles where id = p_user_id) then
    raise exception 'Utilisateur inconnu.' using errcode = 'P0002';
  end if;

  select c into v_unknown
  from unnest(v_codes) as c
  where c not in (select code from public.roles)
  limit 1;
  if v_unknown is not null then
    raise exception 'Rôle inconnu : %', v_unknown using errcode = '22023';
  end if;

  select id into v_super_id from public.roles where code = 'super_admin';
  v_had_super  := exists (select 1 from public.user_roles where user_id = p_user_id and role_id = v_super_id);
  v_gets_super := 'super_admin' = any (v_codes);

  -- Seul un super administrateur peut accorder ou retirer le rôle super_admin.
  if v_had_super is distinct from v_gets_super then
    if not exists (select 1 from public.user_roles where user_id = v_actor and role_id = v_super_id) then
      raise exception 'Seul un super administrateur peut modifier ce rôle.' using errcode = '42501';
    end if;
  end if;

  -- S1 (F2) : hors super administrateur, un rôle ne se donne ou ne se retire que si l'on a toutes ses permissions.
  if not private.is_super_admin() then
    select r.code into v_unknown
    from public.roles r
    where (r.code = any (v_codes)) is distinct from
          exists (select 1 from public.user_roles x where x.user_id = p_user_id and x.role_id = r.id)
      and exists (select 1 from public.role_permissions rp
                  where rp.role_id = r.id and not private.has_permission(rp.permission_code))
    order by r.code
    limit 1;
    if v_unknown is not null then
      raise exception 'Le rôle « % » a des permissions que vous n''avez pas : seul un super administrateur peut le donner ou le retirer.', v_unknown
        using errcode = '42501';
    end if;
  end if;

  -- La plateforme garde toujours au moins un super administrateur actif.
  if v_had_super and not v_gets_super and not exists (
    select 1
    from public.user_roles ur
    join public.profiles p on p.id = ur.user_id
    where ur.role_id = v_super_id and ur.user_id <> p_user_id and p.status = 'active'
  ) then
    raise exception 'Impossible de retirer le dernier super administrateur.' using errcode = '22023';
  end if;

  delete from public.user_roles ur
  using public.roles r
  where ur.role_id = r.id and ur.user_id = p_user_id and r.code <> all (v_codes);

  insert into public.user_roles (user_id, role_id, granted_by)
  select p_user_id, r.id, v_actor
  from public.roles r
  where r.code = any (v_codes)
  on conflict (user_id, role_id) do nothing;

  return query
    select r.code from public.user_roles ur join public.roles r on r.id = ur.role_id
    where ur.user_id = p_user_id order by r.code;
end;
$$;
revoke all on function public.place_order(uuid, public.fulfillment_mode, uuid, text, integer, text, jsonb) from public, anon;
grant execute on function public.place_order(uuid, public.fulfillment_mode, uuid, text, integer, text, jsonb) to authenticated;
revoke all on function public.set_role_permissions(text, text[]) from public, anon;
revoke all on function public.set_user_roles(uuid, text[]) from public, anon;
