import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/features/audit/admin_audit_page.dart';
import 'package:burkibuy/features/audit/audit_repository.dart';

class _Repo extends Mock implements AuditRepository {}

void main() {
  test('résumé : champs changés', () {
    final i = AuditItem.fromJson({
      'id': 1,
      'at': '2026-12-17T10:00:00Z',
      'action': 'update',
      'entity_label': 'Articles',
      'actor': 'Zongo Awa',
      'changes': {
        'price_fcfa': [5000, 5500],
      },
      'record': null,
    });
    expect(i.summary, 'price_fcfa');
    expect(i.actionLabel, 'Modification');
  });

  testWidgets('liste et détail', (tester) async {
    final repo = _Repo();
    when(
      () => repo.page(
        entity: any(named: 'entity'),
        search: any(named: 'search'),
        before: any(named: 'before'),
      ),
    ).thenAnswer(
      (_) async => (
        items: [
          AuditItem.fromJson({
            'id': 1,
            'at': '2026-12-17T10:00:00Z',
            'action': 'update',
            'entity_label': 'Articles',
            'actor': 'Zongo Awa',
            'changes': {
              'price_fcfa': [5000, 5500],
            },
          }),
        ],
        nextBefore: null,
        entities: [(entity: 'public.products', label: 'Articles')],
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          auditRepositoryProvider.overrideWithValue(repo),
          myPermissionsProvider.overrideWith((ref) async => const {'audit.read'}),
        ],
        child: const MaterialApp(home: AdminAuditPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Modification · Articles'), findsOneWidget);
    await tester.tap(find.text('Modification · Articles'));
    await tester.pumpAndSettle();
    expect(find.text('5000 → 5500'), findsOneWidget);
  });
}
