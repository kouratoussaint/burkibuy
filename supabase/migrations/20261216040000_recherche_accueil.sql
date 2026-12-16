-- =============================================================================
-- Jalon 10 · Lot 10.3 — Recherche et accueil
-- 1. Bannières de l'accueil, gérées par l'équipe (catalog.manage) depuis la console : titre, sous-titre, image
--    (bucket catalog-public, dossier banners/), lien (catégorie, article, promotions, nouveautés), période.
-- 2. Recherches tendances : compteur anonyme des termes recherchés (aucun lien avec l'utilisateur), publié
--    quand un terme revient au moins 3 fois en 7 jours.
-- =============================================================================

create table public.home_banners (
  id          uuid primary key default gen_random_uuid(),
  title       text not null check (char_length(btrim(title)) between 1 and 60),
  subtitle    text check (char_length(subtitle) <= 120),
  image_path  text check (image_path ~ '^banners/[A-Za-z0-9._/-]+$'),
  -- Couleur de fond (sans image) : orange de la marque par défaut.
  background  text not null default '#FF7A00' check (background ~ '^#[0-9A-Fa-f]{6}$'),
  link_kind   text not null default 'none' check (link_kind in ('none', 'category', 'product', 'promo', 'newest')),
  link_value  text check (char_length(link_value) <= 200),
  starts_at   timestamptz,
  ends_at     timestamptz,
  position    integer not null default 0,
  active      boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  check (ends_at is null or starts_at is null or ends_at > starts_at),
  check (link_kind not in ('category', 'product') or link_value is not null)
);
create trigger home_banners_updated_at before update on public.home_banners
  for each row execute function private.set_updated_at();
create trigger audit_home_banners after insert or update or delete on public.home_banners
  for each row execute function private.audit_row();

alter table public.home_banners enable row level security;
create policy home_banners_public on public.home_banners for select to anon, authenticated
  using (active and (starts_at is null or starts_at <= now()) and (ends_at is null or ends_at > now()));
create policy home_banners_staff_read on public.home_banners for select to authenticated
  using ((select private.has_permission('catalog.manage')));
create policy home_banners_staff_write on public.home_banners for all to authenticated
  using ((select private.has_permission('catalog.manage')))
  with check ((select private.has_permission('catalog.manage')));
grant select on public.home_banners to anon, authenticated;
grant insert, update, delete on public.home_banners to authenticated;

-- -----------------------------------------------------------------------------
-- Recherches tendances (anonymes)
-- -----------------------------------------------------------------------------
create table private.search_terms (
  term text not null check (char_length(term) between 2 and 40),
  day  date not null default current_date,
  hits integer not null default 1,
  primary key (term, day)
);

create or replace function public.log_search(p_term text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v text := lower(regexp_replace(btrim(coalesce(p_term, '')), '\s+', ' ', 'g'));
begin
  if char_length(v) < 2 or char_length(v) > 40 or v ~ '[0-9]{6,}' or v ~ '@' then
    return; -- trop court, trop long, ou ressemble à un numéro ou une adresse e-mail : non compté
  end if;
  insert into private.search_terms (term) values (v)
  on conflict (term, day) do update set hits = private.search_terms.hits + 1;
  delete from private.search_terms where day < current_date - 30;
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
  select term from private.search_terms
  where day >= current_date - 7
  group by term having sum(hits) >= 3
  order by sum(hits) desc, term
  limit greatest(1, least(p_limit, 20));
$$;
revoke all on function public.trending_searches(integer) from public;
grant execute on function public.trending_searches(integer) to anon, authenticated;
