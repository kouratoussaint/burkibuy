import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/features/audit/admin_audit_page.dart';
import 'package:burkibuy/features/audit/audit_repository.dart';

class _Repo extends Mock implements AuditRepository {}

void main() {
  test('phrase écrite par le serveur', () {
    final i = AuditItem.fromJson({
      'id': 1,
      'at': '2026-12-17T10:00:00Z',
      'action': 'update',
      'entity_label': 'Articles',
      'actor': 'Zongo Awa',
      'line': {
        'tone': 'update',
        'title': 'Article modifié',
        'detail': 'Robe Awa : prix 5 000 F, puis 5 500 F',
        'rows': [
          {'label': 'prix', 'before': '5 000 F', 'after': '5 500 F'},
        ],
      },
      'record': null,
    });
    expect(i.title, 'Article modifié');
    expect(i.rows.single, (label: 'prix', before: '5 000 F', after: '5 500 F'));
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
            'line': {
              'tone': 'update',
              'title': 'Article modifié',
              'detail': 'Robe Awa : prix 5 000 F, puis 5 500 F',
              'rows': [
                {'label': 'prix', 'before': '5 000 F', 'after': '5 500 F'},
              ],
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
    expect(find.text('Article modifié'), findsOneWidget);
    await tester.tap(find.text('Article modifié'));
    await tester.pumpAndSettle();
    expect(find.textContaining('5 000 F, puis 5 500 F', findRichText: true), findsWidgets);
    expect(find.byKey(const ValueKey('export-action')), findsOneWidget);
  });
}
