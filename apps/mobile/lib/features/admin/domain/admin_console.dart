import 'admin_modules.dart';

/// Console Android de l'équipe (lot 10.1b, maquettes D30) : onglets du bas, menu « Plus » et écran d'ouverture.
/// Ces règles n'adaptent que l'interface : chaque écran et chaque action restent contrôlés en base.

enum ConsoleTab {
  home('Accueil', '/admin/tableau-de-bord', ['stats.read', 'orders.read']),
  orders('Commandes', '/admin/commandes', ['orders.read']),
  deliveries('Livraisons', '/admin/livraisons', ['deliveries.manage', 'orders.manage']),
  products('Articles', '/admin/catalogue', ['catalog.manage', 'stock.read']),
  more('Plus', null, []);

  const ConsoleTab(this.label, this.route, this.anyOf);
  final String label;
  final String? route;
  final List<String> anyOf;

  bool allowedFor(Set<String> permissions) => this == more || anyOf.any(permissions.contains);
}

/// Onglets visibles : ceux que les permissions ouvrent ; « Plus » toujours.
List<ConsoleTab> visibleConsoleTabs(Set<String> permissions) => [
  for (final t in ConsoleTab.values)
    if (t.allowedFor(permissions)) t,
];

/// Écran d'ouverture selon le rôle (D29), déduit des permissions renvoyées par le serveur.
sealed class ConsoleLanding {
  const ConsoleLanding();
}

/// Ouvrir un onglet.
class LandOnTab extends ConsoleLanding {
  const LandOnTab(this.tab);
  final ConsoleTab tab;
}

/// Ouvrir un écran du menu « Plus » par-dessus l'onglet [tab] (retour vers cet onglet).
class LandOnScreen extends ConsoleLanding {
  const LandOnScreen(this.route, {this.tab = ConsoleTab.more});
  final String route;
  final ConsoleTab tab;
}

/// Livreur → « Mes livraisons » ; caissier → captures de paiement à vérifier (lot 10.5) ; manager et super
/// administrateur → Accueil. Un compte qui gère les commandes reste sur l'Accueil.
ConsoleLanding consoleLandingFor(Set<String> permissions) {
  final managesOrders = permissions.contains('orders.manage');
  if (!managesOrders && permissions.contains('deliveries.manage')) return const LandOnTab(ConsoleTab.deliveries);
  if (!managesOrders && permissions.contains('payments.record')) return const LandOnScreen('/admin/captures');
  final tabs = visibleConsoleTabs(permissions);
  return LandOnTab(tabs.first);
}

/// Groupes du menu « Plus » (maquette ADM-M-Plus).
const consoleMenuGroups = <(String, List<String>)>[
  ('Ventes', ['/admin/captures', '/admin/paiements', '/admin/retours', '/admin/clients', '/admin/tableau-de-bord']),
  ('Catalogue', ['/admin/avis', '/admin/guides-tailles', '/admin/tarification', '/admin/personnalisation']),
  ('Boutique en ligne', ['/admin/accueil-boutique', '/admin/faq', '/admin/notifications']),
  ('Administration', ['/admin/utilisateurs', '/admin/parametres', '/admin/paiement-mobile', '/admin/donnees-test']),
];

/// Description courte de chaque entrée du menu « Plus ».
const consoleMenuHints = <String, String>{
  '/admin/captures': 'Paiements mobiles à vérifier',
  '/admin/retours': 'Demandes de retour et d\'échange',
  '/admin/faq': 'Centre d\'aide des clients',
  '/admin/tableau-de-bord': 'Ventes, périodes, rapports',
  '/admin/paiements': 'Encaissements, reçus, journal',
  '/admin/paiement-mobile': 'Numéros Orange Money et Moov Money',
  '/admin/clients': 'Fiches, historique, suspension',
  '/admin/avis': 'Modération',
  '/admin/guides-tailles': 'Tableaux affichés sur les fiches',
  '/admin/tarification': 'Règles de prix',
  '/admin/personnalisation': 'Zones et modèles',
  '/admin/notifications': 'Modèles, envois',
  '/admin/accueil-boutique': 'Bannières de l\'accueil',
  '/admin/utilisateurs': 'Équipe et rôles',
  '/admin/parametres': 'Livraison, numéros, boutique',
  '/admin/donnees-test': 'Articles de test',
};

/// Menu « Plus » filtré : seulement les modules livrés que le rôle ouvre ; groupes vides retirés.
List<(String, List<AdminModule>)> consoleMenuFor(Set<String> permissions, {bool personalization = false}) {
  final visible = {for (final m in visibleAdminModules(permissions, personalization: personalization)) m.route: m};
  return [
    for (final (title, routes) in consoleMenuGroups)
      if (routes.any(visible.containsKey)) (title, [for (final r in routes) ?visible[r]]),
  ];
}
