-- =============================================================================
-- MON MOOD. — Référentiel des permissions et des rôles (données de référence)
-- Matrice initiale validée le 13/12/2026 (rapport §7.6, M12 confirmé).
-- Les rôles restent configurables ensuite par set_role_permissions.
-- Le rôle « client » est implicite : tout compte connecté est client.
-- =============================================================================

insert into public.permissions (code, module, description) values
  ('catalog.manage',       'catalogue',     'Gérer catégories, produits, variantes, médias et disponibilité'),
  ('zones.manage',         'personnalisation', 'Gérer les zones de personnalisation et les compatibilités techniques'),
  ('templates.manage',     'personnalisation', 'Créer et modifier les modèles prédéfinis'),
  ('templates.publish',    'personnalisation', 'Publier une version de modèle'),
  ('pricing.read',         'tarification',  'Consulter les règles tarifaires'),
  ('pricing.manage',       'tarification',  'Modifier les règles tarifaires en brouillon'),
  ('pricing.publish',      'tarification',  'Publier une version de règles tarifaires'),
  ('orders.read',          'commandes',     'Consulter les commandes'),
  ('orders.manage',        'commandes',     'Traiter les commandes et les demandes de modification'),
  ('orders.cancel',        'commandes',     'Annuler une commande'),
  ('reviews.perform',      'controle',      'Effectuer la revue humaine avant fabrication'),
  ('production.read',      'production',    'Consulter les tâches de production'),
  ('production.manage',    'production',    'Gérer les tâches de production'),
  ('production.files',     'production',    'Accéder aux fichiers et paquets de production'),
  ('quality.record',       'production',    'Enregistrer un contrôle qualité'),
  ('deliveries.manage',    'livraison',     'Gérer les livraisons et retraits'),
  ('payments.record',      'paiements',     'Enregistrer un encaissement'),
  ('payments.void',        'paiements',     'Annuler un encaissement'),
  ('customers.read',       'clients',       'Consulter les clients et leurs adresses'),
  ('customers.manage',     'clients',       'Gérer les comptes clients (statut)'),
  ('users.manage',         'administration', 'Gérer les comptes de l''équipe et leurs rôles'),
  ('roles.manage',         'administration', 'Modifier les permissions des rôles'),
  ('stats.read',           'statistiques',  'Consulter les tableaux de bord'),
  ('stats.finance',        'statistiques',  'Consulter les indicateurs financiers'),
  ('notifications.manage', 'notifications', 'Gérer les modèles et canaux de notification'),
  ('settings.manage',      'administration', 'Modifier les paramètres de la plateforme'),
  ('audit.read',           'administration', 'Consulter le journal d''audit'),
  ('exports.run',          'administration', 'Lancer des exports administratifs'),
  ('stock.read',           'stock',         'Consulter les niveaux et mouvements de stock'),
  ('stock.manage',         'stock',         'Enregistrer des mouvements de stock')
on conflict (code) do nothing;

insert into public.roles (code, name, description, is_system) values
  ('super_admin', 'Super administrateur', 'Toutes les permissions', true),
  ('manager',     'Manager',              'Pilotage commercial et opérationnel', true),
  ('designer',    'Designer',             'Modèles, revue des créations', true),
  ('production',  'Responsable production', 'Fabrication, fichiers, contrôle qualité, stock', true),
  ('livraison',   'Responsable livraison', 'Livraisons et retraits', true),
  ('caissier',    'Caissier',             'Encaissements et suivi financier', true)
on conflict (code) do nothing;

-- super_admin : toutes les permissions.
insert into public.role_permissions (role_id, permission_code)
select r.id, p.code from public.roles r cross join public.permissions p
where r.code = 'super_admin'
on conflict do nothing;

insert into public.role_permissions (role_id, permission_code)
select r.id, m.permission_code
from (values
  -- Manager : tout sauf gestion des utilisateurs, des rôles et des paramètres.
  ('manager', 'catalog.manage'), ('manager', 'zones.manage'), ('manager', 'templates.manage'),
  ('manager', 'templates.publish'), ('manager', 'pricing.read'), ('manager', 'pricing.manage'),
  ('manager', 'pricing.publish'), ('manager', 'orders.read'), ('manager', 'orders.manage'),
  ('manager', 'orders.cancel'), ('manager', 'reviews.perform'), ('manager', 'production.read'),
  ('manager', 'production.manage'), ('manager', 'production.files'), ('manager', 'quality.record'),
  ('manager', 'deliveries.manage'), ('manager', 'payments.record'), ('manager', 'payments.void'),
  ('manager', 'customers.read'), ('manager', 'customers.manage'), ('manager', 'stats.read'),
  ('manager', 'stats.finance'), ('manager', 'notifications.manage'), ('manager', 'audit.read'),
  ('manager', 'exports.run'), ('manager', 'stock.read'), ('manager', 'stock.manage'),
  -- Designer
  ('designer', 'templates.manage'), ('designer', 'templates.publish'), ('designer', 'orders.read'),
  ('designer', 'reviews.perform'), ('designer', 'production.read'), ('designer', 'customers.read'),
  -- Responsable production
  ('production', 'orders.read'), ('production', 'reviews.perform'), ('production', 'production.read'),
  ('production', 'production.manage'), ('production', 'production.files'), ('production', 'quality.record'),
  ('production', 'customers.read'), ('production', 'stock.read'), ('production', 'stock.manage'),
  -- Responsable livraison (encaissement à la livraison : à confirmer, non accordé par défaut)
  ('livraison', 'orders.read'), ('livraison', 'deliveries.manage'), ('livraison', 'customers.read'),
  -- Caissier
  ('caissier', 'orders.read'), ('caissier', 'pricing.read'), ('caissier', 'payments.record'),
  ('caissier', 'customers.read'), ('caissier', 'stats.read'), ('caissier', 'stats.finance')
) as m (role_code, permission_code)
join public.roles r on r.code = m.role_code
on conflict do nothing;

-- Paramètres publics initiaux (aucune valeur métier inventée).
insert into public.app_settings (key, value, is_public) values
  ('legal.terms_version', '"2026-12-13"'::jsonb, true),
  ('app.min_android_version', '"8.0"'::jsonb, true),
  ('payment.online_enabled', 'false'::jsonb, true)
on conflict (key) do nothing;
