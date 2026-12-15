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
  AdminModule('/admin/tableau-de-bord', 'Tableau de bord', ['stats.read', 'orders.read'], milestone: 'J7'),
  AdminModule('/admin/commandes', 'Commandes', ['orders.read']),
  AdminModule('/admin/production', 'Production', ['production.read'], milestone: 'J8'),
  AdminModule('/admin/catalogue', 'Catalogue', ['catalog.manage', 'stock.read']),
  AdminModule('/admin/avis', 'Avis clients', ['catalog.manage']),
  AdminModule('/admin/personnalisation', 'Personnalisation', ['zones.manage', 'templates.manage']),
  AdminModule('/admin/tarification', 'Tarification', ['pricing.read', 'pricing.manage']),
  AdminModule('/admin/clients', 'Clients', ['customers.read'], milestone: 'J7'),
  AdminModule('/admin/livraisons', 'Livraisons', ['deliveries.manage'], milestone: 'J8'),
  AdminModule('/admin/paiements', 'Paiements', ['payments.record'], milestone: 'J8'),
  AdminModule('/admin/utilisateurs', 'Utilisateurs & Rôles', ['users.manage']),
  AdminModule('/admin/statistiques', 'Statistiques & Rapports', ['stats.read'], milestone: 'J7'),
  AdminModule('/admin/fichiers', 'Fichiers de production', ['production.files'], milestone: 'J8'),
  AdminModule('/admin/notifications', 'Notifications', ['notifications.manage']),
  AdminModule('/admin/parametres', 'Paramètres', ['settings.manage'], milestone: 'J7'),
];

List<AdminModule> visibleAdminModules(Set<String> permissions) =>
    adminModules.where((m) => m.anyOf.any(permissions.contains)).toList();
