import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/admin/data/admin_email_repository.dart';
import 'package:burkibuy/features/admin/presentation/admin_email_settings.dart';

class _Repo extends Mock implements AdminEmailRepository {}

void main() {
  tearDown(MmToast.hide);

  test('adresses : une par ligne ou séparées par des virgules', () {
    expect(parseRecipients('a@x.bf\nb@x.bf, c@x.bf ;'), ['a@x.bf', 'b@x.bf', 'c@x.bf']);
  });

  testWidgets('réglages enregistrés : adresses, expéditeur, action décochée', (tester) async {
    final repo = _Repo();
    when(repo.get).thenAnswer(
      (_) async => AdminEmailSettings.fromJson({
        'recipients': <String>[],
        'sender': null,
        'configured': false,
        'events': [
          {'code': 'order.new', 'label': 'Nouvelle commande d’un client', 'group': 'Commandes', 'enabled': true},
          {'code': 'order.status', 'label': 'Changement d’étape d’une commande', 'group': 'Commandes', 'enabled': true},
        ],
      }),
    );
    when(
      () => repo.save(
        recipients: any(named: 'recipients'),
        sender: any(named: 'sender'),
        events: any(named: 'events'),
      ),
    ).thenAnswer((_) async {});
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [adminEmailRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(home: Scaffold(body: AdminEmailSettingsView())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Envoi pas encore activé'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('mail-recipients')), 'patron@burkibuy.com');
    await tester.enterText(find.byKey(const ValueKey('mail-sender')), 'notifications@burkibuy.com');
    await tester.tap(find.byKey(const ValueKey('mail-event-order.status')));
    await tester.tap(find.byKey(const ValueKey('mail-save')));
    await tester.pumpAndSettle();
    verify(
      () => repo.save(
        recipients: ['patron@burkibuy.com'],
        sender: 'notifications@burkibuy.com',
        events: {'order.new': true, 'order.status': false},
      ),
    ).called(1);
  });
}
