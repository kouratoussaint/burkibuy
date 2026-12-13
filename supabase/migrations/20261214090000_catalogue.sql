-- =============================================================================
-- Jalon 3 · Lot 3.1 — Base du catalogue
-- Catégories, produits, variantes (taille, couleur), médias, favoris.
-- Modèle : rapport d'architecture, section 7.2 (module Catalogue) et 7.4 (bucket catalog-public).
-- Le stock (D9, S1–S5) fait l'objet du lot 3.4 ; ici, `availability` est le
-- statut commercial de la variante (proposée ou non à la vente).
-- Lecture publique de ce qui est publié ; écriture réservée à catalog.manage (RLS).
-- =============================================================================

create type public.publication_status as enum ('draft', 'published', 'archived');
create type public.variant_availability as enum ('available', 'unavailable');
create type public.product_media_kind as enum (
  'photo', 'face_front', 'face_back', 'face_left', 'face_right', 'model_3d'
);

-- -----------------------------------------------------------------------------
-- Catégories (arborescence simple par parent_id)
-- -----------------------------------------------------------------------------
create table public.categories (
  id          uuid primary key default gen_random_uuid(),
  parent_id   uuid references public.categories (id) on delete restrict,
  slug        text not null unique check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  name        text not null check (char_length(name) between 1 and 80),
  description text check (char_length(description) <= 500),
  position    integer not null default 0,
  status      public.publication_status not null default 'draft',
  image_path  text,
  created_by  uuid default auth.uid() references auth.users (id) on delete set null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  check (parent_id is null or parent_id <> id)
);
comment on table public.categories is 'Catégories du catalogue (ex. T-shirts, Casquettes, Mugs).';
create index categories_parent_idx on public.categories (parent_id, position);

-- -----------------------------------------------------------------------------
-- Produits
-- -----------------------------------------------------------------------------
create table public.products (
  id           uuid primary key default gen_random_uuid(),
  category_id  uuid references public.categories (id) on delete restrict,
  slug         text not null unique check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  name         text not null check (char_length(name) between 1 and 120),
  description  text check (char_length(description) <= 4000),
  -- Famille technique libre (textile, accessoire, objet…) : liste définitive à confirmer par l'atelier.
  product_kind text check (char_length(product_kind) <= 40),
  position     integer not null default 0,
  status       public.publication_status not null default 'draft',
  published_at timestamptz,
  search       tsvector generated always as (
                 to_tsvector('french', coalesce(name, '') || ' ' || coalesce(description, ''))
               ) stored,
  created_by   uuid default auth.uid() references auth.users (id) on delete set null,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);
comment on table public.products is 'Produits personnalisables. Visibles du public quand status = published.';
create index products_category_idx on public.products (category_id, status, position);
create index products_search_idx on public.products using gin (search);

-- -----------------------------------------------------------------------------
-- Variantes (taille × couleur)
-- -----------------------------------------------------------------------------
create table public.product_variants (
  id           uuid primary key default gen_random_uuid(),
  product_id   uuid not null references public.products (id) on delete cascade,
  sku          text not null unique check (sku ~ '^[A-Z0-9]+(-[A-Z0-9]+)*$'),
  size         text check (char_length(size) <= 20),
  color_name   text check (char_length(color_name) <= 40),
  color_hex    text check (color_hex ~ '^#[0-9A-F]{6}$'),
  material     text check (char_length(material) <= 80),
  availability public.variant_availability not null default 'available',
  position     integer not null default 0,
  archived_at  timestamptz,
  created_by   uuid default auth.uid() references auth.users (id) on delete set null,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  unique (product_id, id)
);
comment on table public.product_variants is 'Variantes vendables. Le stock quantitatif (lot 3.4) s''y rattachera.';
create unique index product_variants_combo_idx
  on public.product_variants (product_id, coalesce(size, ''), coalesce(color_name, ''))
  where archived_at is null;

-- -----------------------------------------------------------------------------
-- Médias (photos, vues par face, modèle 3D) — fichiers dans le bucket catalog-public
-- -----------------------------------------------------------------------------
create table public.product_media (
  id          uuid primary key default gen_random_uuid(),
  product_id  uuid not null references public.products (id) on delete cascade,
  variant_id  uuid,
  kind        public.product_media_kind not null default 'photo',
  path        text not null check (path ~ '^products/[0-9a-f-]{36}/'),
  alt_text    text check (char_length(alt_text) <= 200),
  position    integer not null default 0,
  created_by  uuid default auth.uid() references auth.users (id) on delete set null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  -- Un média de variante appartient forcément au même produit.
  foreign key (product_id, variant_id) references public.product_variants (product_id, id) on delete cascade,
  -- Le fichier est rangé sous le dossier de son produit.
  check (split_part(path, '/', 2) = product_id::text)
);
create index product_media_product_idx on public.product_media (product_id, variant_id, position);

-- -----------------------------------------------------------------------------
-- Favoris
-- -----------------------------------------------------------------------------
create table public.favorites (
  user_id    uuid not null default auth.uid() references auth.users (id) on delete cascade,
  product_id uuid not null references public.products (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, product_id)
);
create index favorites_product_idx on public.favorites (product_id);

-- -----------------------------------------------------------------------------
-- Déclencheurs : dates, publication, audit
-- -----------------------------------------------------------------------------
create trigger categories_updated_at before update on public.categories
  for each row execute function private.set_updated_at();
create trigger products_updated_at before update on public.products
  for each row execute function private.set_updated_at();
create trigger product_variants_updated_at before update on public.product_variants
  for each row execute function private.set_updated_at();
create trigger product_media_updated_at before update on public.product_media
  for each row execute function private.set_updated_at();

-- Date de première publication conservée ; renseignée au passage en « published ».
create or replace function private.products_published_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status = 'published' and new.published_at is null then
    new.published_at := now();
  end if;
  return new;
end;
$$;
create trigger products_published_at before insert or update of status on public.products
  for each row execute function private.products_published_at();

create trigger audit_categories after insert or update or delete on public.categories
  for each row execute function private.audit_row();
create trigger audit_products after insert or update or delete on public.products
  for each row execute function private.audit_row();
create trigger audit_product_variants after insert or update or delete on public.product_variants
  for each row execute function private.audit_row();
create trigger audit_product_media after insert or update or delete on public.product_media
  for each row execute function private.audit_row();

-- -----------------------------------------------------------------------------
-- Visibilité publique
-- -----------------------------------------------------------------------------
-- Un produit est visible s'il est publié et que sa catégorie (si elle existe) l'est aussi.
create or replace function private.product_is_public(p_product_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.products p
    left join public.categories c on c.id = p.category_id
    where p.id = p_product_id
      and p.status = 'published'
      and (p.category_id is null or c.status = 'published')
  );
$$;
revoke all on function private.product_is_public(uuid) from public;
grant execute on function private.product_is_public(uuid) to anon, authenticated;

-- -----------------------------------------------------------------------------
-- RLS
-- -----------------------------------------------------------------------------
alter table public.categories enable row level security;
alter table public.products enable row level security;
alter table public.product_variants enable row level security;
alter table public.product_media enable row level security;
alter table public.favorites enable row level security;

-- Catégories
create policy "categories: lecture publique des publiées" on public.categories
  for select to anon, authenticated using (status = 'published');
create policy "categories: lecture complète catalog.manage" on public.categories
  for select to authenticated using ((select private.has_permission('catalog.manage')));
create policy "categories: création catalog.manage" on public.categories
  for insert to authenticated with check ((select private.has_permission('catalog.manage')));
create policy "categories: modification catalog.manage" on public.categories
  for update to authenticated
  using ((select private.has_permission('catalog.manage')))
  with check ((select private.has_permission('catalog.manage')));
create policy "categories: suppression des brouillons catalog.manage" on public.categories
  for delete to authenticated using (status = 'draft' and (select private.has_permission('catalog.manage')));

-- Produits
create policy "products: lecture publique des publiés" on public.products
  for select to anon, authenticated using ((select private.product_is_public(id)));
create policy "products: lecture complète catalog.manage" on public.products
  for select to authenticated using ((select private.has_permission('catalog.manage')));
create policy "products: création catalog.manage" on public.products
  for insert to authenticated with check ((select private.has_permission('catalog.manage')));
create policy "products: modification catalog.manage" on public.products
  for update to authenticated
  using ((select private.has_permission('catalog.manage')))
  with check ((select private.has_permission('catalog.manage')));
-- Un produit déjà publié s'archive (les futures commandes y feront référence) ; seuls les brouillons se suppriment.
create policy "products: suppression des brouillons catalog.manage" on public.products
  for delete to authenticated using (status = 'draft' and (select private.has_permission('catalog.manage')));

-- Variantes
create policy "variants: lecture publique (produit publié, variante active)" on public.product_variants
  for select to anon, authenticated
  using (archived_at is null and (select private.product_is_public(product_id)));
create policy "variants: lecture complète catalog.manage" on public.product_variants
  for select to authenticated using ((select private.has_permission('catalog.manage')));
create policy "variants: écriture catalog.manage" on public.product_variants
  for all to authenticated
  using ((select private.has_permission('catalog.manage')))
  with check ((select private.has_permission('catalog.manage')));

-- Médias
create policy "media: lecture publique (produit publié)" on public.product_media
  for select to anon, authenticated using ((select private.product_is_public(product_id)));
create policy "media: lecture complète catalog.manage" on public.product_media
  for select to authenticated using ((select private.has_permission('catalog.manage')));
create policy "media: écriture catalog.manage" on public.product_media
  for all to authenticated
  using ((select private.has_permission('catalog.manage')))
  with check ((select private.has_permission('catalog.manage')));

-- Favoris : chacun les siens, uniquement sur un produit visible.
create policy "favorites: lecture des siens" on public.favorites
  for select to authenticated using (user_id = (select auth.uid()));
create policy "favorites: ajout sur produit publié" on public.favorites
  for insert to authenticated
  with check (user_id = (select auth.uid()) and (select private.product_is_public(product_id)));
create policy "favorites: retrait des siens" on public.favorites
  for delete to authenticated using (user_id = (select auth.uid()));

-- -----------------------------------------------------------------------------
-- Bucket catalog-public : lecture publique, écriture catalog.manage
-- -----------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'catalog-public', 'catalog-public', true, 10485760,
  array['image/jpeg', 'image/png', 'image/webp', 'model/gltf-binary']
)
on conflict (id) do nothing;

create policy "catalog-public: lecture" on storage.objects
  for select to anon, authenticated using (bucket_id = 'catalog-public');
create policy "catalog-public: dépôt catalog.manage" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'catalog-public' and (select private.has_permission('catalog.manage')));
create policy "catalog-public: remplacement catalog.manage" on storage.objects
  for update to authenticated
  using (bucket_id = 'catalog-public' and (select private.has_permission('catalog.manage')))
  with check (bucket_id = 'catalog-public' and (select private.has_permission('catalog.manage')));
create policy "catalog-public: suppression catalog.manage" on storage.objects
  for delete to authenticated
  using (bucket_id = 'catalog-public' and (select private.has_permission('catalog.manage')));
