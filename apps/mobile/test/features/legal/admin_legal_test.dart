import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/legal/admin/admin_legal_pages.dart';
import 'package:burkibuy/features/legal/admin/legal_admin_repository.dart';
import 'package:burkibuy/features/legal/legal_document.dart';

class _Repo extends Mock implements LegalAdminRepository {}

LegalDetail _detail({bool draft = false}) => LegalDetail.fromJson({
  'id': 'cgu',
  'title': 'Conditions générales',
  'body': '## Objet\n\nTexte **publié**.',
  'version': '2026-12-16',
  'requires_acceptance': true,
  'published_at': '2026-12-16T10:00:00Z',
  'published_by': 'Koura T.',
  'draft': draft
      ? {'title': 'Conditions générales', 'body': 'Brouillon', 'updated_at': '2026-12-17T18:00:00Z', 'updated_by': null}
      : null,
  'versions': [
    {
      'id': 'v1',
      'version': '2026-12-16',
      'title': 'Conditions générales',
      'minor': false,
      'note': 'Version de départ (docs/legal)',
      'published_at': '2026-12-16T10:00:00Z',
      'published_by': null,
    },
  ],
});

void main() {
  late _Repo repo;
  setUp(() {
    repo = _Repo();
    when(repo.list).thenAnswer(
      (_) async => [
        (
          id: 'cgu',
          title: 'Conditions générales',
          version: '2026-12-16',
          requiresAcceptance: true,
          draftAt: DateTime(2026, 12, 17),
          draftBy: null,
          versions: 1,
        ),
        (
          id: 'confidentialite',
          title: 'Politique de confidentialité',
          version: '2026-12-17',
          requiresAcceptance: true,
          draftAt: null,
          draftBy: null,
          versions: 2,
        ),
      ],
    );
    when(() => repo.get('cgu')).thenAnswer((_) async => _detail());
    when(() => repo.saveDraft(any(), any(), any())).thenAnswer((_) async {});
    when(
      () => repo.publish(
        any(),
        minor: any(named: 'minor'),
        note: any(named: 'note'),
      ),
    ).thenAnswer((_) async => (version: '2026-12-16', acceptance: false));
  });
  tearDown(MmToast.hide);

  Future<void> pump(WidgetTester tester, Widget home, {Set<String> perms = const {'settings.manage'}}) async {
    tester.view.physicalSize = const Size(1080, 3000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          legalAdminRepositoryProvider.overrideWithValue(repo),
          legalRemoteProvider.overrideWithValue((id) async => null),
          myPermissionsProvider.overrideWith((ref) async => perms),
        ],
        child: MaterialApp(home: home),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('liste : versions et brouillon en cours', (tester) async {
    await pump(tester, const AdminLegalPage());
    expect(find.text('Version du 16/12/2026 · brouillon en cours'), findsOneWidget);
    expect(find.text('Version du 17/12/2026'), findsOneWidget);
  });

  testWidgets('liste : réservée à « Paramètres »', (tester) async {
    await pump(tester, const AdminLegalPage(), perms: const {'orders.read'});
    expect(find.text('Accès réservé'), findsOneWidget);
  });

  testWidgets('rédiger : intertitre, aperçu, brouillon puis correction mineure', (tester) async {
    await pump(tester, const AdminLegalEditPage(id: 'cgu'));
    expect(find.text('Enregistré'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('legal-body')), 'Nouvelle section');
    await tester.tap(find.byKey(const ValueKey('mark-h2')));
    await tester.pump();
    expect(find.text('## Nouvelle section'), findsOneWidget);
    await tester.tap(find.text('Aperçu'));
    await tester.pumpAndSettle();
    expect(find.text('Nouvelle section'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('legal-publish')));
    await tester.pumpAndSettle();
    expect(find.textContaining('devra accepter ce texte'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('publish-minor')));
    await tester.enterText(find.byKey(const ValueKey('publish-note')), 'Coquille');
    await tester.tap(find.byKey(const ValueKey('publish-confirm')));
    await tester.pumpAndSettle();
    verify(() => repo.saveDraft('cgu', 'Conditions générales', '## Nouvelle section')).called(1);
    verify(() => repo.publish('cgu', minor: true, note: 'Coquille')).called(1);
    expect(find.text('Correction publiée.'), findsOneWidget);
  });

  testWidgets('historique des versions', (tester) async {
    await pump(tester, const AdminLegalEditPage(id: 'cgu'));
    await tester.tap(find.text('Historique'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nouvelle version · 16/12/2026'), findsOneWidget);
  });
}
