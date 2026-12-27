import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/design_system/theme.dart';
import 'package:burkibuy/features/admin/data/admin_users_repository.dart';
import 'package:burkibuy/features/admin/domain/admin_modules.dart';
import 'package:burkibuy/features/admin/presentation/admin_users_page.dart';
import 'package:burkibuy/features/admin/presentation/team_invite_pages.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MockRepo extends Mock implements AdminUsersRepository {}

Map<String, dynamic> _row({String status = 'active', List<String> roles = const ['caissier'], int total = 2}) => {
  'user_id': '00000000-0000-4000-8000-000000000001',
  'email': 'caisse@burkibuy.bf',
  'first_name': 'Awa',
  'last_name': 'Zongo',
  'whatsapp_e164': '+22670000000',
  'status': status,
  'roles': roles,
  'created_at': '2026-12-13T12:00:00Z',
  'total_count': total,
};

void main() {
  group('Modules admin filtrés par permissions', () {
    test('aucun module sans permission', () => expect(visibleAdminModules({}), isEmpty));
    test('Utilisateurs & Rôles seulement avec users.manage', () {
      expect(visibleAdminModules({'orders.read'}).map((m) => m.label), isNot(contains('Utilisateurs & Rôles')));
      expect(visibleAdminModules({'users.manage'}).single.label, 'Utilisateurs & Rôles');
    });
    test('modules pas encore livrés et personnalisation (en pause) masqués', () {
      final all = adminModules.expand((m) => m.anyOf).toSet();
      expect(visibleAdminModules(all).map((m) => m.label), [
        'Tableau de bord',
        'Commandes',
        'Boutiques',
        'Signalements',
        'Demandes de badge',
        'Versements',
        'Argent des vendeurs',
        'Place de marché',
        'Livraison des vendeurs',
        'Catalogue',
        'Marques',
        'Avis clients',
        'Fournisseurs',
        'Dépenses',
        'Accueil et bannières',
        'Promotions et codes',
        'Guides des tailles',
        'Clients',
        'Livraisons',
        'Captures de paiement',
        'Retours',
        'Paiements',
        'Caisse et remises',
        'Utilisateurs & Rôles',
        'Notifications',
        'Paramètres',
        'Textes juridiques',
        'Journal des opérations',
        'Paiement mobile',
        'Questions fréquentes',
        'Données de test',
      ]);
      expect(visibleAdminModules(all, personalization: true).map((m) => m.label), contains('Personnalisation'));
      expect(visibleAdminModules(all, personalization: true).map((m) => m.label), contains('Tarification'));
    });
    test('36 modules (… + place de marché, V1 et V3)', () => expect(adminModules, hasLength(36)));
    test('modules disponibles : commandes, catalogue, avis, personnalisation, tarification, livraisons, utilisateurs, notifications, paramètres, données de test', () {
      expect(adminModules.where((m) => m.available).map((m) => m.label), [
        'Tableau de bord',
        'Commandes',
        'Boutiques',
        'Signalements',
        'Demandes de badge',
        'Versements',
        'Argent des vendeurs',
        'Place de marché',
        'Livraison des vendeurs',
        'Catalogue',
        'Marques',
        'Avis clients',
        'Fournisseurs',
        'Dépenses',
        'Accueil et bannières',
        'Promotions et codes',
        'Guides des tailles',
        'Personnalisation',
        'Tarification',
        'Clients',
        'Livraisons',
        'Captures de paiement',
        'Retours',
        'Paiements',
        'Caisse et remises',
        'Utilisateurs & Rôles',
        'Notifications',
        'Paramètres',
        'Textes juridiques',
        'Journal des opérations',
        'Paiement mobile',
        'Questions fréquentes',
        'Données de test',
      ]);
    });
  });

  group('Données et erreurs', () {
    test('lit une ligne de admin_list_users', () {
      final u = AdminUser.fromJson(_row(status: 'suspended'));
      expect(u.displayName, 'Zongo Awa');
      expect(u.active, isFalse);
      expect(u.roles, ['caissier']);
    });
    test('refuse un statut inconnu', () {
      expect(() => AdminUser.fromJson(_row(status: 'deleted')), throwsFormatException);
    });
    test('refus de droit : message générique', () {
      expect(
        mapAdminError(const PostgrestException(message: 'permission denied', code: '42501')).message,
        'Vous n\'avez pas la permission d\'effectuer cette action.',
      );
    });
    test('message métier du serveur conservé', () {
      const msg = 'Impossible de retirer le dernier super administrateur.';
      expect(mapAdminError(const PostgrestException(message: msg, code: '22023')).message, msg);
    });
  });

  group('Écran Utilisateurs & Rôles', () {
    late _MockRepo repo;
    setUp(() {
      repo = _MockRepo();
      when(() => repo.listRoles()).thenAnswer((_) async => [const AdminRole(code: 'caissier', name: 'Caissier')]);
      when(repo.invitations).thenAnswer((_) async => const []);
      when(() => repo.teamOverview())
          .thenAnswer((_) async => (roles: {'caissier': 2}, staff: 3, clients: 214, guests: 4, suspended: 1));
    });

    Future<void> pump(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 1200));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [adminUsersRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(theme: MmTheme.light(), home: const AdminUsersPage()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('affiche les comptes, leurs rôles et leur statut', (tester) async {
      when(
        () => repo.listUsers(
          search: any(named: 'search'),
          staffOnly: any(named: 'staffOnly'),
          page: any(named: 'page'),
          filter: any(named: 'filter'),
        ),
      ).thenAnswer((_) async => [AdminUser.fromJson(_row(status: 'suspended', total: 1))]);
      await pump(tester);
      expect(find.text('Zongo Awa'), findsOneWidget);
      expect(find.text('Caissier'), findsOneWidget);
      expect(find.text('Suspendu'), findsOneWidget);
      expect(find.text('Charger plus'), findsNothing);
      expect(find.text('Équipe 3'), findsOneWidget);
      expect(find.text('Clients 214'), findsOneWidget);
      await tester.tap(find.text('Suspendus 1'));
      await tester.pumpAndSettle();
      verify(() => repo.listUsers(search: '', staffOnly: false, page: 0, filter: 'suspended')).called(1);
    });

    testWidgets('propose « Charger plus » quand il reste des comptes', (tester) async {
      when(
        () => repo.listUsers(
          search: any(named: 'search'),
          staffOnly: any(named: 'staffOnly'),
          page: any(named: 'page'),
          filter: any(named: 'filter'),
        ),
      ).thenAnswer((_) async => [AdminUser.fromJson(_row(total: 40))]);
      await pump(tester);
      expect(find.text('Charger plus'), findsOneWidget);
    });

    testWidgets('affiche l\'erreur du serveur', (tester) async {
      when(
        () => repo.listUsers(
          search: any(named: 'search'),
          staffOnly: any(named: 'staffOnly'),
          page: any(named: 'page'),
          filter: any(named: 'filter'),
        ),
      ).thenThrow(const AdminFailure('Vous n\'avez pas la permission d\'effectuer cette action.'));
      await pump(tester);
      expect(find.text('Vous n\'avez pas la permission d\'effectuer cette action.'), findsOneWidget);
    });

    testWidgets('la recherche n\'interroge le serveur qu\'après la frappe', (tester) async {
      when(
        () => repo.listUsers(
          search: any(named: 'search'),
          staffOnly: any(named: 'staffOnly'),
          page: any(named: 'page'),
          filter: any(named: 'filter'),
        ),
      ).thenAnswer((_) async => []);
      await pump(tester);
      expect(find.text('Aucune personne ne correspond.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'a');
      await tester.enterText(find.byType(TextField), 'aw');
      await tester.enterText(find.byType(TextField), 'awa');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      verify(() => repo.listUsers(search: 'awa', staffOnly: true, page: 0, filter: null)).called(1);
      verifyNever(() => repo.listUsers(search: 'aw', staffOnly: true, page: 0, filter: null));
    });
  });
}
