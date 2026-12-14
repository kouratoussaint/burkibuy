-- =============================================================================
-- Jalon 5 · Lot 5.4 — Modèle 3D de chaque produit (ADR-004 : model_viewer_plus)
-- L'admin associe à un produit un des modèles 3D PROVISOIRES livrés avec l'application
-- (formes génériques aux dimensions courantes, décrites dans packages/creation_schema/models_3d.json).
-- Sans association, l'aperçu reste en 2D. Les vrais modèles de l'atelier (A10) arriveront
-- par dépôt d'un fichier GLB (lot 5.5) : la table recevra alors le chemin du fichier.
-- =============================================================================

create table public.product_3d_models (
  product_id  uuid primary key references public.products (id) on delete cascade,
  -- Liste fermée : les modèles embarqués dans l'application (models_3d.json, même ordre).
  model_key   text not null check (model_key in ('tshirt', 'mug', 'gourde', 'tote-bag', 'coque')),
  updated_by  uuid default auth.uid() references auth.users (id) on delete set null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
comment on table public.product_3d_models is
  'Modèle 3D de l''aperçu par produit (lot 5.4 : modèles provisoires embarqués). Absent : aperçu 2D.';

-- Auteur de la dernière modification : toujours l'utilisateur connecté.
create or replace function private.product_3d_models_author()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_by := auth.uid();
  return new;
end;
$$;
create trigger product_3d_models_author before insert or update on public.product_3d_models
  for each row execute function private.product_3d_models_author();
create trigger product_3d_models_updated_at before update on public.product_3d_models
  for each row execute function private.set_updated_at();
create trigger audit_product_3d_models after insert or update or delete on public.product_3d_models
  for each row execute function private.audit_row();

alter table public.product_3d_models enable row level security;

-- Le client voit le modèle des produits publiés ; l'équipe (zones.manage) voit et règle tout.
create policy "modeles 3d: lecture publique (produit publié)" on public.product_3d_models
  for select to anon, authenticated using ((select private.product_is_public(product_id)));
create policy "modeles 3d: lecture complète zones.manage" on public.product_3d_models
  for select to authenticated using ((select private.has_permission('zones.manage')));
create policy "modeles 3d: création zones.manage" on public.product_3d_models
  for insert to authenticated with check ((select private.has_permission('zones.manage')));
create policy "modeles 3d: modification zones.manage" on public.product_3d_models
  for update to authenticated
  using ((select private.has_permission('zones.manage')))
  with check ((select private.has_permission('zones.manage')));
create policy "modeles 3d: suppression zones.manage" on public.product_3d_models
  for delete to authenticated using ((select private.has_permission('zones.manage')));

-- Droits explicites (les privilèges par défaut du projet accordent tout) ; RLS en plus.
revoke all on public.product_3d_models from anon, authenticated;
grant select on public.product_3d_models to anon, authenticated;
grant delete on public.product_3d_models to authenticated;
-- Auteur et dates sont posés par le serveur.
grant insert (product_id, model_key) on public.product_3d_models to authenticated;
grant update (model_key) on public.product_3d_models to authenticated;
