/// Modules de l'administration (mêmes entrées et mêmes permissions que l'admin Web).
class AdminModule {
  const AdminModule(this.route, this.label, this.anyOf, {this.milestone});

  final String route;
  final String label;

  /// Au moins une de ces permissions est requise pour afficher le module.
  final List<String> anyOf;

  /// Jalon de livraison si le module n'est pas encore disponible.
  final String? milestone;

  bool get available => milestone == null;
}

const adminModules = <AdminModule>[
  AdminModule('/admin/tableau-de-bord', 'Tableau de bord', ['stats.read', 'orders.read']),
  AdminModule('/admin/commandes', 'Commandes', ['orders.read']),
  AdminModule('/admin/vendeurs', 'Boutiques', ['shops.read']),
  AdminModule('/admin/signalements', 'Signalements', ['shops.read']),
  AdminModule('/admin/badges', 'Demandes de badge', ['shops.verify']),
  AdminModule('/admin/versements', 'Versements', ['shops.payouts']),
  AdminModule('/admin/argent-vendeurs', 'Argent des vendeurs', ['settings.manage']),
  AdminModule('/admin/place-de-marche', 'Place de marché', ['settings.manage']),
  AdminModule('/admin/livraison-vendeurs', 'Livraison des vendeurs', ['settings.manage']),
  AdminModule('/admin/production', 'Production', ['production.read'], milestone: 'J8'),
  AdminModule('/admin/catalogue', 'Catalogue', ['catalog.manage', 'stock.read']),
  AdminModule('/admin/marques', 'Marques', ['catalog.manage']),
  AdminModule('/admin/avis', 'Avis clients', ['catalog.manage']),
  AdminModule('/admin/fournisseurs', 'Fournisseurs', ['stock.read']),
  AdminModule('/admin/depenses', 'Dépenses', ['expenses.manage']),
  AdminModule('/admin/accueil-boutique', 'Accueil et bannières', ['catalog.manage']),
  AdminModule('/admin/promotions', 'Promotions et codes', ['catalog.manage']),
  AdminModule('/admin/guides-tailles', 'Guides des tailles', ['catalog.manage']),
  AdminModule('/admin/personnalisation', 'Personnalisation', ['zones.manage', 'templates.manage']),
  AdminModule('/admin/tarification', 'Tarification', ['pricing.read', 'pricing.manage']),
  AdminModule('/admin/clients', 'Clients', ['customers.read']),
  AdminModule('/admin/livraisons', 'Livraisons', ['deliveries.manage', 'orders.manage']),
  AdminModule('/admin/captures', 'Captures de paiement', ['payments.record']),
  AdminModule('/admin/retours', 'Retours', ['orders.manage']),
  AdminModule('/admin/paiements', 'Paiements', ['payments.record', 'payments.void']),
  AdminModule('/admin/caisse', 'Caisse et remises', ['payments.record', 'payments.void']),
  AdminModule('/admin/utilisateurs', 'Utilisateurs & Rôles', ['users.manage']),
  AdminModule('/admin/statistiques', 'Statistiques & Rapports', ['stats.read'], milestone: 'J7'),
  AdminModule('/admin/fichiers', 'Fichiers de production', ['production.files'], milestone: 'J8'),
  AdminModule('/admin/notifications', 'Notifications', ['notifications.manage']),
  AdminModule('/admin/parametres', 'Paramètres', ['settings.manage']),
  AdminModule('/admin/textes-juridiques', 'Textes juridiques', ['settings.manage']),
  AdminModule('/admin/journal', 'Journal des opérations', ['audit.read']),
  AdminModule('/admin/paiement-mobile', 'Paiement mobile', ['settings.manage']),
  AdminModule('/admin/faq', 'Questions fréquentes', ['settings.manage']),
  AdminModule('/admin/donnees-test', 'Données de test', ['settings.manage']),
];

/// Modules liés à la personnalisation, masqués tant qu'elle est en pause (D20).
// Tarification : règles de prix des devis de personnalisation, inutiles pour la boutique (16/12/2026).
const personalizationModuleRoutes = {'/admin/personnalisation', '/admin/tarification'};

/// Modules affichés : ceux que les permissions ouvrent, déjà livrés et, tant que la personnalisation est en
/// pause, hors personnalisation (boutique d'abord, D20).
List<AdminModule> visibleAdminModules(Set<String> permissions, {bool personalization = false}) => adminModules
    .where(
      (m) =>
          m.available &&
          (personalization || !personalizationModuleRoutes.contains(m.route)) &&
          m.anyOf.any(permissions.contains),
    )
    .toList();
