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
  AdminModule('/admin/badges', 'Demandes de vérification', ['shops.verify']),
  AdminModule('/admin/retraits', 'Retraits et sommes dues', ['shops.payouts']),
  AdminModule('/admin/place-de-marche', 'Place de marché', ['settings.manage']),
  AdminModule('/admin/catalogue', 'Catalogue', ['catalog.manage', 'stock.read']),
  AdminModule('/admin/marques', 'Marques', ['catalog.manage']),
  AdminModule('/admin/avis', 'Avis', ['catalog.manage']),
  AdminModule('/admin/fournisseurs', 'Fournisseurs', ['stock.read']),
  AdminModule('/admin/depenses', 'Dépenses', ['expenses.manage']),
  AdminModule('/admin/accueil-boutique', 'Accueil et bannières', ['catalog.manage']),
  AdminModule('/admin/promotions', 'Promotions et codes', ['catalog.manage']),
  AdminModule('/admin/guides-tailles', 'Guide des tailles', ['catalog.manage']),
  AdminModule('/admin/clients', 'Clients', ['customers.read']),
  AdminModule('/admin/livraisons', 'Livraisons', ['deliveries.manage', 'orders.manage']),
  AdminModule('/admin/captures', 'Captures à vérifier', ['payments.record']),
  AdminModule('/admin/retours', 'Retours', ['orders.manage']),
  AdminModule('/admin/paiements', 'Encaissements et caisse', ['payments.record', 'payments.void']),
  AdminModule('/admin/caisse', 'Caisse et remises', ['payments.record', 'payments.void']),
  AdminModule('/admin/utilisateurs', 'Utilisateurs & Rôles', ['users.manage']),
  AdminModule('/admin/statistiques', 'Statistiques & Rapports', ['stats.read'], milestone: 'J7'),
  AdminModule('/admin/notifications', 'Notifications', ['notifications.manage']),
  AdminModule('/admin/parametres', 'Paramètres', ['settings.manage']),
  AdminModule('/admin/textes-juridiques', 'Textes juridiques', ['settings.manage']),
  AdminModule('/admin/journal', 'Journal des opérations', ['audit.read']),
  AdminModule('/admin/paiement-mobile', 'Paiement mobile', ['settings.manage']),
  AdminModule('/admin/faq', 'Questions fréquentes', ['settings.manage']),
  AdminModule('/admin/donnees-test', 'Données de test', ['settings.manage']),
];

/// Modules affichés : ceux que les permissions ouvrent et déjà livrés. Les outils d'atelier (production,
/// personnalisation, tarification) sont retirés de la console (lot C2, 29/12/2026).
List<AdminModule> visibleAdminModules(Set<String> permissions) =>
    adminModules.where((m) => m.available && m.anyOf.any(permissions.contains)).toList();
