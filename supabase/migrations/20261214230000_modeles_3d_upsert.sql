-- =============================================================================
-- Jalon 5 · Lot 5.4 — correctif : choix du modèle 3D refusé (« permission ») depuis l'admin.
-- Les applications enregistrent par « upsert » PostgREST : INSERT … ON CONFLICT (product_id)
-- DO UPDATE SET product_id = excluded.product_id, model_key = excluded.model_key.
-- PostgreSQL exige le droit UPDATE sur chaque colonne de ce SET, y compris product_id :
-- il manquait. La RLS (zones.manage) reste le contrôle d'accès.
-- =============================================================================
grant update (product_id, model_key) on public.product_3d_models to authenticated;
