import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/features/admin/data/console_repository.dart';
import 'package:burkibuy/features/admin/domain/admin_console.dart';
import 'package:burkibuy/features/admin/presentation/admin_console_page.dart';
import 'package:burkibuy/features/profile/presentation/profile_providers.dart';

const _manager = {
  'catalog.manage',
  'orders.read',
  'orders.manage',
  'deliveries.manage',
  'payments.record',
  'payments.void',
  'customers.read',
  'stats.read',
  'stock.read',
  'notifications.manage',
  'pricing.read',
};
const _livreur = {'orders.read', 'deliveries.manage', 'customers.read', 'payments.record'};
const _caissier = {'orders.read', 'pricing.read', 'payments.record', 'customers.read', 'stats.read', 'stats.finance'};

void main() {
  group('Console : onglets et ouverture par rôle (D29)', () {
    test('manager : cinq onglets, ouverture sur l\'Accueil', () {
      expect(visibleConsoleTabs(_manager).map((t) => t.label), [
        'Accueil',
        'Commandes',
        'Livraisons',
        'Articles',
        'Plus',
      ]);
      expect((consoleLandingFor(_manager) as LandOnTab).tab, ConsoleTab.home);
    });

    test('livreur : ouverture sur « Livraisons », sans onglet Articles', () {
      expect(visibleConsoleTabs(_livreur).map((t) => t.label), ['Accueil', 'Commandes', 'Livraisons', 'Plus']);
      expect((consoleLandingFor(_livreur) as LandOnTab).tab, ConsoleTab.deliveries);
    });

    test('caissier : ouverture sur les paiements, retour vers « Plus »', () {
      expect(visibleConsoleTabs(_caissier).map((t) => t.label), ['Accueil', 'Commandes', 'Plus']);
      final landing = consoleLandingFor(_caissier) as LandOnScreen;
      expect(landing.route, '/admin/captures');
      expect(landing.tab, ConsoleTab.more);
    });

    test('compte avec seulement la gestion des utilisateurs : « Plus »', () {
      expect(visibleConsoleTabs({'users.manage'}), [ConsoleTab.more]);
      expect((consoleLandingFor({'users.manage'}) as LandOnTab).tab, ConsoleTab.more);
    });

    test('menu « Plus » groupé comme le Web (lot C2) ; groupes vides retirés ; outils d’atelier retirés', () {
      final menu = consoleMenuFor(_caissier);
      expect(menu.map((g) => g.$1), ['Pilotage', 'Commandes']);
      expect(menu.first.$2.map((m) => m.route), ['/admin/tableau-de-bord']);
      expect(menu.last.$2.map((m) => m.label), ['Captures à vérifier', 'Encaissements et caisse', 'Clients']);
      final all = consoleMenuFor({..._manager, 'users.manage', 'settings.manage', 'zones.manage', 'shops.read'});
      expect(all.map((g) => g.$1), [
        'Pilotage',
        'Commandes',
        'Place de marché',
        'Catalogue',
        'Vitrine',
        'Administration',
      ]);
      final routes = all.expand((g) => g.$2).map((m) => m.route).toList();
      // Une seule entrée par écran : réglages de la place de marché, paiement mobile et caisse sont ailleurs.
      expect(
        routes,
        isNot(anyOf(contains('/admin/place-de-marche'), contains('/admin/paiement-mobile'), contains('/admin/caisse'))),
      );
      expect(routes, isNot(anyOf(contains('/admin/personnalisation'), contains('/admin/tarification'))));
      expect(routes.last, '/admin/donnees-test', reason: 'Données de test en bas d’Administration');
      expect(consoleMenuFor({'shops.read'}).single.$2.map((m) => m.label), ['Boutiques', 'Signalements']);
      // Tuile « Stock » : ouvre la section Stocks du catalogue pour qui lit le stock.
      expect(consoleMenuFor({'stock.read'}).single.$2.map((m) => m.route), [consoleStockRoute, '/admin/fournisseurs']);
      expect(consoleMenuFor({'expenses.manage'}).single.$2.single.route, '/admin/depenses');
      expect(consoleTileLabels[consoleStockRoute], 'Stock');
      expect(consoleTileLabels['/admin/retraits'], 'Retraits et sommes dues');
    });
  });

  group('Écran de la console', () {
    Future<GoRouter> pump(WidgetTester tester, Set<String> perms) async {
      final router = GoRouter(
        initialLocation: '/admin',
        routes: [
          GoRoute(
            path: '/accueil',
            builder: (_, _) => const Scaffold(body: Text('Boutique')),
          ),
          GoRoute(path: '/admin', builder: (_, _) => const AdminConsolePage()),
          GoRoute(
            path: '/admin/captures',
            builder: (_, _) => const Scaffold(body: Text('Écran paiements')),
          ),
          GoRoute(
            path: '/admin/utilisateurs',
            builder: (_, _) => const Scaffold(body: Text('Écran utilisateurs')),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            myPermissionsProvider.overrideWith((ref) async => perms),
            currentUserEmailProvider.overrideWithValue('equipe@burkibuy.bf'),
            profileProvider.overrideWith((ref) => Future.error('hors ligne')),
            consoleHeaderProvider.overrideWith(
              (ref) async => (
                name: 'Awa Ouédraogo',
                roles: ['Administrateur'],
                returnsOpen: 2,
                reportsOpen: 3,
                payoutsPending: 2,
                badgesPending: null,
                brandsPending: null,
              ),
            ),
            consoleOverviewProvider.overrideWith((ref) async => ConsoleOverview.fromJson(const {'proofs': 3})),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('« Plus » : modules du rôle, puis ouverture d\'un module', (tester) async {
      await pump(tester, {'users.manage'});
      expect(find.text('ADMINISTRATION'), findsOneWidget);
      expect(find.text('COMMANDES'), findsNothing);
      expect(find.text('equipe@burkibuy.bf'), findsOneWidget);
      expect(find.text('Awa Ouédraogo'), findsOneWidget);
      expect(find.byKey(const ValueKey('role-Administrateur')), findsOneWidget);
      await tester.tap(find.text('Équipe et rôles'));
      await tester.pumpAndSettle();
      expect(find.text('Écran utilisateurs'), findsOneWidget);
    });

    testWidgets('caissier : la console s\'ouvre sur les paiements ; retour vers « Plus »', (tester) async {
      final router = await pump(tester, _caissier);
      expect(find.text('Écran paiements'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('COMMANDES'), findsOneWidget);
      expect(find.text('Encaissements et caisse'), findsOneWidget);
      // Pastille du nombre de captures à vérifier sur la tuile.
      expect(
        find.descendant(of: find.byKey(const ValueKey('menu-/admin/captures')), matching: find.text('3')),
        findsOneWidget,
      );
    });

    testWidgets('« Retour à la boutique »', (tester) async {
      await pump(tester, {'users.manage'});
      await tester.tap(find.text('Retour à la boutique'));
      await tester.pumpAndSettle();
      expect(find.text('Boutique'), findsOneWidget);
    });
  });
}
